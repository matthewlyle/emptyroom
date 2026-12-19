#!/bin/bash
# Downloads the sample raws (CC0, raw.pixls.us) into ~/.cache/emptyroom-fixtures, skipping files
# already there. Prints the folder path last.
set -euo pipefail

dir="${EMPTYROOM_FIXTURES_DIR:-$HOME/.cache/emptyroom-fixtures}"
base="https://raw.pixls.us/data/Sony"
# Only one DSC-RX100M3 sample exists on raw.pixls.us.
files=(
  "ILCE-7M3/_DSC0009.ARW"
  "ILCE-7M3/_DSC0010.ARW"
  "ILCE-7M3/UNCOMPRESSED_14bit.ARW"
  "DSC-RX100M3/DSC00734.ARW"
)

mkdir -p "$dir"
for f in "${files[@]}"; do
  out="$dir/${f%%/*}_${f##*/}"
  [ -s "$out" ] && continue
  echo "downloading $f"
  curl -fsSL --retry 3 -o "$out.part" "$base/$f"
  mv "$out.part" "$out"
done
echo "$dir"
