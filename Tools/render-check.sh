#!/bin/bash
# Renders every fixture with every golden case in EmptyRoomKit/Tests/Golden/ and prints the
# difference from the stored image. With no cases yet it prints that and exits 0.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
golden="$root/EmptyRoomKit/Tests/Golden"

shopt -s nullglob
cases=("$golden"/*.json)
if [ ${#cases[@]} -eq 0 ]; then
  echo "render-check: no golden cases in EmptyRoomKit/Tests/Golden, nothing to compare"
  exit 0
fi
echo "render-check: ${#cases[@]} golden cases found, but the renderer does not exist yet" >&2
exit 1
