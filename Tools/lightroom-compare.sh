#!/bin/bash
# Renders every case of the Lightroom kit in EmptyRoom, compares it to Lightroom's export of the
# same file, and prints the mean and 95th-percentile CIEDE2000 per case (mean <= 2 pass, <= 3
# close, worse FAIL; cases for tools not built yet show "not built"). Writes results.csv and a
# contact sheet of the 8 worst cases (EmptyRoom left, Lightroom right) to <kit>/compare/.
#
#   Tools/lightroom-compare.sh [--kit DIR] [--exports DIR]
#   Tools/lightroom-compare.sh --fake     proof run: EmptyRoom's own renders stand in for the
#                                         exports (temp folder); every case must read ≈ 0
#
# Defaults: kit ~/EmptyRoom Lightroom Kit (Tools/lightroom-kit.sh), exports <kit>/exports.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
kit="$HOME/EmptyRoom Lightroom Kit"; exports=""; fake=0
while [ $# -gt 0 ]; do
  case "$1" in
    --kit) kit="$2"; shift 2 ;;
    --exports) exports="$2"; shift 2 ;;
    --fake) fake=1; shift ;;
    *) echo "usage: $0 [--kit DIR] [--exports DIR] [--fake]" >&2; exit 2 ;;
  esac
done
[ -d "$kit" ] || { echo "no kit at $kit: run Tools/lightroom-kit.sh" >&2; exit 1; }
out="$kit/compare"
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
[ "$fake" = 1 ] && echo "fake run: every compared case must read mean 0.00 (contact sheet was in a temp folder)"
rm -f "$log"
