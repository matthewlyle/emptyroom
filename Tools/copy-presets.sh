#!/bin/bash
# Xcode build phase: copies the owner's paid presets into the app bundle's Presets/ folder.
# VSCO Film (Standard + Toolkit folders) and SMAL (Lightroom versions) .lrtemplate files only.
# The folder is never committed; when it is missing the build still succeeds without presets.
set -euo pipefail

src="${EMPTYROOM_PRESETS_SRC:-$HOME/Photos/LR Presets}"
dest="${TARGET_BUILD_DIR:?}/${UNLOCALIZED_RESOURCES_FOLDER_PATH:?}/Presets"

rm -rf "$dest"
if [ ! -d "$src" ]; then
  echo "note: $src not found, building without bundled presets"
  exit 0
fi

# copy_templates <pack> <folder>: every .lrtemplate under folder, keeping its subfolder name
copy_templates() {
  local pack="$1" folder="$2" f rel
  while IFS= read -r -d '' f; do
    rel="${f#"$(dirname "$folder")"/}"
    mkdir -p "$dest/$pack/$(dirname "$rel")"
    cp "$f" "$dest/$pack/$rel"
  done < <(find "$folder" -type f -name '*.lrtemplate' -print0)
}

shopt -s nullglob
for d in "$src"/VSCO_Film*/"Develop Presets"/*Standard* "$src"/VSCO_Film*/"Develop Presets"/*Toolkit*; do
  [ -d "$d" ] && copy_templates "VSCO Film" "$d"
done
for d in "$src"/SMAL*/*/Lightroom/*; do
  [ -d "$d" ] && copy_templates "SMAL" "$d"
done
echo "bundled $(find "$dest" -name '*.lrtemplate' 2>/dev/null | wc -l | tr -d ' ') presets"
