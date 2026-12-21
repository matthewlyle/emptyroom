#!/bin/bash
# Usage: Tools/mac-probe.sh <n> <TestClass>
# Builds this worktree ad-hoc signed as gg.mld.emptyroom.agent, runs one UI test class, and exports
# the test's screenshots to /tmp/<n>-mac-shots. Runs take turns on the Mac's one screen through a
# lock, so several agents can call it at once. The build (~300 MB) is deleted when the run ends; a
# failed run keeps its log and result bundle in /tmp/emptyroom-probe-<n>.
set -euo pipefail

[ $# -eq 2 ] || { echo "usage: $0 <n> <TestClass>" >&2; exit 2; }
n="$1"; class="$2"
root="$(cd "$(dirname "$0")/.." && pwd)"
out="/tmp/$n-mac-shots"
work="/tmp/emptyroom-probe-$n"
lock=/tmp/emptyroom-mac-probe.lock

# mkdir is the lock; a lock whose owner is gone is taken over.
while ! mkdir "$lock" 2>/dev/null; do
  pid="$(cat "$lock/pid" 2>/dev/null || true)"
  if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then rm -rf "$lock"; continue; fi
  echo "mac-probe: waiting for run of pid ${pid:-?}"
  sleep 5
done
echo $$ > "$lock/pid"
trap 'rm -rf "$lock"' EXIT

session="$(ioreg -n Root -d1 -a | plutil -p -)"
if grep -q '"CGSSessionScreenIsLocked" => true' <<<"$session"; then
  echo "mac-probe: the Mac's screen is locked, so UI tests cannot run; unlock it and retry" >&2; exit 3
fi

rm -rf "$out" "$work"
mkdir -p "$out" "$work"
fixtures="$("$root/Tools/fixtures.sh" | tail -1)"

cd "$root"
EMPTYROOM_DATA_DIR="/tmp/emptyroom-$n" EMPTYROOM_FIXTURES_DIR="$fixtures" \
TEST_RUNNER_EMPTYROOM_DATA_DIR="/tmp/emptyroom-$n" TEST_RUNNER_EMPTYROOM_FIXTURES_DIR="$fixtures" \
xcodebuild test \
  -project EmptyRoom.xcodeproj -scheme EmptyRoomProbe -destination 'platform=macOS' \
  -derivedDataPath "$work/DerivedData" -resultBundlePath "$work/result.xcresult" \
  -only-testing:"EmptyRoomUITests/$class" \
  PRODUCT_BUNDLE_IDENTIFIER=gg.mld.emptyroom.agent CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual \
  DEVELOPMENT_TEAM= > "$work/xcodebuild.log" 2>&1 || {
    rm -rf "$work/DerivedData"
    tail -40 "$work/xcodebuild.log" >&2; echo "mac-probe: test run failed, log $work/xcodebuild.log" >&2; exit 1; }

xcrun xcresulttool export attachments --path "$work/result.xcresult" --output-path "$out" >/dev/null
# attachments are exported under opaque names; rename them from the manifest
python3 - "$out" <<'PY'
import json, os, sys
d = sys.argv[1]
m = json.load(open(os.path.join(d, "manifest.json")))
for t in m:
    for a in t.get("attachments", []):
        src = os.path.join(d, a["exportedFileName"])
        ext = os.path.splitext(src)[1]
        name = a.get("suggestedHumanReadableName", a["exportedFileName"])
        base = os.path.splitext(name)[0] if name.endswith(ext) else name
        dst = os.path.join(d, base.replace("/", "_") + ext)
        if os.path.exists(src): os.rename(src, dst)
os.remove(os.path.join(d, "manifest.json"))
PY
rm -rf "$work"
echo "mac-probe: screenshots in $out"
ls "$out"
