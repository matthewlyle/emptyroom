#!/bin/bash
# Renders every fixture with every golden case in EmptyRoomKit/Tests/Golden/ and prints the
# difference from the stored image. Pass --update to rewrite the stored images.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
[ "${1:-}" = "--update" ] && export EMPTYROOM_UPDATE_GOLDEN=1
swift test --package-path "$root/EmptyRoomKit" --filter GoldenTests 2>&1 | grep -E "golden |error|passed|failed|Executed"
