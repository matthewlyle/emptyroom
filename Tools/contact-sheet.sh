#!/bin/bash
# Usage: Tools/contact-sheet.sh <milestone> [shots-dir...]
# Tiles the latest Mac probe screenshots into /tmp/<milestone>-contact-sheet.png. With no
# directories it uses every /tmp/*-mac-shots, newest screenshots last. Needs ImageMagick.
set -euo pipefail

[ $# -ge 1 ] || { echo "usage: $0 <milestone> [shots-dir...]" >&2; exit 2; }
name="${1//[^A-Za-z0-9._-]/-}"; shift
dirs=("$@")
[ ${#dirs[@]} -gt 0 ] || dirs=(/tmp/*-mac-shots)

files=()
while IFS= read -r f; do files+=("$f"); done < <(find "${dirs[@]}" -maxdepth 1 -name '*.png' -print0 2>/dev/null | xargs -0 ls -tr 2>/dev/null)
[ ${#files[@]} -gt 0 ] || { echo "contact-sheet: no probe screenshots found" >&2; exit 1; }

out="/tmp/$name-contact-sheet.png"
montage "${files[@]}" -tile 3x -geometry 640x400+8+8 -background '#111' -fill white \
  -label '%t' "$out"
echo "$out (${#files[@]} screenshots)"
