#!/bin/bash
# Builds ~/EmptyRoom Lightroom Kit/ (outside the repo): a raw copy plus an .xmp sidecar for every
# case in Tools/lightroom-cases.json, 20 presets from ~/Photos/LR Presets, and a README.txt with
# the owner's steps. The owner round-trips it through Lightroom once; Tools/lightroom-compare.sh
# then measures EmptyRoom against the exports.
#
#   Tools/lightroom-kit.sh [--kit DIR] [--owner-a7ii FILE]... [--owner-rx100 FILE]... [--presets DIR]
#
# --owner-a7ii / --owner-rx100 (repeatable): the owner's own raws, copied in (the originals are
# only read) and run through the cases tagged "owner" in the cases file.
# Rebuilding keeps the kit's exports/ folder.
set -euo pipefail
exec bun "$(cd "$(dirname "$0")" && pwd)/lightroom-kit.ts" "$@"
