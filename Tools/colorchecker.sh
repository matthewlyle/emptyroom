#!/bin/bash
# Renders the cached ColorChecker studio-scene raws unedited (white balance picked on the chart's
# neutral patch) and prints per-patch CIELAB D50, ΔE2000, ΔL*, ΔC* and Δh against the published
# ColorChecker Classic values, then the mean ΔE2000, for each camera in Tools/colorchecker-charts.json.
# Needs the raws in ~/.cache/emptyroom-fixtures/colorchecker/ (see Tools/colorchecker-README.md).
# Prints CSV; `--check` also compares with Tools/colorchecker-baseline.csv and prints the change.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
out="$(mktemp)"
trap 'rm -f "$out"' EXIT
EMPTYROOM_COLORCHECKER=1 swift test --package-path "$root/EmptyRoomKit" --filter ColorCheckerTests/measuresChart 2>&1 \
  | tee /dev/stderr | sed -n 's/^colorchecker: //p' > "$out" 2>/dev/null || true
if grep -q ': missing ' "$out"; then grep ': missing ' "$out" >&2; exit 1; fi
if [ "${1:-}" = "--check" ]; then
  base="$root/Tools/colorchecker-baseline.csv"
  echo "change in ΔE2000 against $(basename "$base") (negative is closer to the chart):"
  awk -F, 'NR==FNR { if ($1 ~ /^[A-Za-z0-9-]+$/ && $2 != "patch") b[$1","$2] = $7; next }
           $2 ~ /^([0-9]+|mean)$/ && $7 != "" { k = $1","$2; if (k in b) printf "%s %s: %+.2f\n", $1, $2, $7 - b[k] }' "$base" "$out"
else
  grep -v 'white balance\|^camera,patch' "$out"
fi
