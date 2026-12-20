#!/bin/bash
# Renders every case of the Lightroom kit in EmptyRoom, compares it to Lightroom's export of the
# same file, and prints per case the total CIEDE2000 and the effect (what the case changes from
# `default`, EmptyRoom vs Lightroom, with how big each side's change is). The verdict uses the
# effect (the total for `default`): <= 2 pass, <= 3 close, worse FAIL; a case whose Lightroom
# change is too small to measure is "unmeasurable"; cases for tools not built yet show "not
# built". Vignette, sharpening, noise reduction, texture and grain have their own measures (see
# LightroomCompareTests.swift). The summary splits fitting photos from held-back `owner-*` ones.
# Writes results.csv and a contact sheet of the 8 worst cases (EmptyRoom left, Lightroom right)
# to <kit>/compare/<branch or sha>/, one folder per branch so runs never overwrite each other.
#
# Ratchet: Tools/lightroom-baseline.csv (case,photo,effect) is committed. Each case's change
# against it is printed, and the script exits 1 when any case got worse by more than 0.3.
# A PR that changes renders updates it with --update-baseline.
#
#   Tools/lightroom-compare.sh [--kit DIR] [--exports DIR] [--update-baseline]
#   Tools/lightroom-compare.sh --fake     proof run: EmptyRoom's own renders stand in for the
#                                         exports (temp folder); every case must read ≈ 0
#
# Defaults: kit ~/EmptyRoom Lightroom Kit (Tools/lightroom-kit.sh), exports <kit>/exports.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
kit="$HOME/EmptyRoom Lightroom Kit"; exports=""; fake=0; update=0
while [ $# -gt 0 ]; do
  case "$1" in
    --kit) kit="$2"; shift 2 ;;
    --exports) exports="$2"; shift 2 ;;
    --fake) fake=1; shift ;;
    --update-baseline) update=1; shift ;;
    *) echo "usage: $0 [--kit DIR] [--exports DIR] [--fake] [--update-baseline]" >&2; exit 2 ;;
  esac
done
[ -d "$kit" ] || { echo "no kit at $kit: run Tools/lightroom-kit.sh" >&2; exit 1; }
run="$(git -C "$root" rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
[ -n "$run" ] && [ "$run" != HEAD ] || run="$(git -C "$root" rev-parse --short HEAD)"
out="$kit/compare/${run//\//-}"
if [ "$fake" = 1 ]; then
  tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
  exports="$tmp/exports"; out="$tmp/compare"; mode=fake
else
  exports="${exports:-$kit/exports}"; mode=compare
  ls "$exports"/*.[tTjJpP]* >/dev/null 2>&1 || { echo "no exports in $exports: do the Lightroom steps in $kit/README.txt" >&2; exit 1; }
fi

log="$(mktemp)"
status=0
EMPTYROOM_LR_MODE="$mode" EMPTYROOM_LR_KIT="$kit" EMPTYROOM_LR_EXPORTS="$exports" \
EMPTYROOM_LR_CASES="$root/Tools/lightroom-cases.json" EMPTYROOM_LR_OUT="$out" \
  swift test --package-path "$root/EmptyRoomKit" --filter LightroomCompareTests >"$log" 2>&1 || status=$?
grep -E "^lrcompare " "$log" | sed 's/^lrcompare //' || true
[ "$status" = 0 ] || { grep -E "error|failed|Expectation" "$log" | head -20; echo "compare failed (log: $log)" >&2; exit "$status"; }
rm -f "$log"
if [ "$fake" = 1 ]; then
  echo "fake run: every compared case must read 0.00 (contact sheet was in a temp folder)"
  exit 0
fi
echo "results: $out/results.csv"

baseline="$root/Tools/lightroom-baseline.csv"
if [ "$update" = 1 ]; then
  { echo "case,photo,effect"
    awk -F, 'NR>1 && $7!="" && $11!="unmeasurable" {print $1","$3","$7}' "$out/results.csv"; } >"$baseline"
  echo "baseline updated: $baseline"
  exit 0
fi
[ -f "$baseline" ] || { echo "no $baseline: run with --update-baseline" >&2; exit 1; }
awk -F, '
  FNR==NR { if (FNR>1) base[$1","$2]=$3; next }
  FNR>1 && $7!="" && $11!="unmeasurable" {
    k=$1","$3
    if (k in base) {
      d=$7-base[k]
      printf "ratchet %-28s %-34s %6.2f -> %6.2f  %+.2f%s\n", $1, $3, base[k], $7, d, (d>0.3 ? "  WORSE" : "")
      if (d>0.3) { bad++; names=names " " $1 "(" $3 ")" }
    } else printf "ratchet %-28s %-34s new %6.2f\n", $1, $3, $7
  }
  END { if (bad) { print "ratchet FAILED: worse by more than 0.3:" names; exit 1 } print "ratchet ok" }
' "$baseline" "$out/results.csv"
