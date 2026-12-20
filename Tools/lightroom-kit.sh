#!/bin/bash
# Builds ~/EmptyRoom Lightroom Kit/ (outside the repo): a raw copy plus an .xmp sidecar for every
# case in Tools/lightroom-cases.json, 20 presets from ~/Photos/LR Presets, and a README.txt with
# the owner's steps. The owner round-trips it through Lightroom once; Tools/lightroom-compare.sh
# then measures EmptyRoom against the exports.
#
#   Tools/lightroom-kit.sh [--chart-trial] [--kit DIR] [--owner-a7ii FILE]... [--owner-rx100 FILE]... [--presets DIR]
#
# --owner-a7ii / --owner-rx100 (repeatable): the owner's own raws, copied in (the originals are
# only read) and run through the cases tagged "owner" in the cases file.
# Rebuilding only adds: files already in the kit (and exports/) are never rewritten. Every new raw
# gets a unique ImageUniqueID; the run fails if two raws share an md5. --chart-trial also writes
# chart-trial/ (a gray ramp and a colour grid with sidecars) to test whether Lightroom (cloud)
# applies a sidecar to a non-raw file.
set -euo pipefail
exec bun "$(cd "$(dirname "$0")" && pwd)/lightroom-kit.ts" "$@"
