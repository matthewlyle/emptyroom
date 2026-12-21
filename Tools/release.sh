#!/bin/bash
# Builds, signs (Developer ID), notarizes and publishes an EmptyRoom release.
#
#   Tools/release.sh [--dry-run] <version>
#
# --dry-run runs every precondition check, reports all that fail, prints the plan and stops
# before building. Run it first on the release Mac.
#
# One-time setup on each release Mac (owner):
#   - "Developer ID Application" certificate for team LQ2SFRWR75 in the login keychain
#   - xcrun notarytool store-credentials emptyroom-notary --apple-id <id> --team-id LQ2SFRWR75 \
#       --password <app-specific password>
#   - the Sparkle EdDSA key in the login keychain (first run of Sparkle's generate_keys; the
#     script finds it in the build's SourcePackages and prints the public key it uses)
#   - gh auth login
set -euo pipefail

REPO="matthewlyle/emptyroom"
TEAM="LQ2SFRWR75"
PROFILE="emptyroom-notary"
PAGES_BRANCH="gh-pages"
APPCAST_BASE="https://github.com/$REPO/releases/download"

dry=0
if [ "${1:-}" = "--dry-run" ]; then dry=1; shift; fi
version="${1:-}"
[ $# -eq 1 ] || { echo "usage: Tools/release.sh [--dry-run] <version>" >&2; exit 2; }
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must be MAJOR.MINOR.PATCH, got '$version'" >&2; exit 2; }

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
tag="v$version"
failed=0
fail() { echo "✗ $1" >&2; failed=1; }
ok() { echo "✓ $1"; }

# --- the changelog entry: from the top "## " heading to the next one -----------------------
changelog_entry() {
  awk '/^## /{ if (n++) exit } n' CHANGELOG.md
}

# --- preconditions --------------------------------------------------------------------------
check_changelog() {
  [ -f CHANGELOG.md ] || { fail "CHANGELOG.md is missing (Tools/changelog.sh $version drafts it)"; return; }
  local top; top="$(grep -m1 '^## ' CHANGELOG.md || true)"
  if [[ "$top" =~ ^##\ ${version//./\\.}([:\ ]|$) ]]; then ok "top CHANGELOG.md entry is $version"
  else fail "top CHANGELOG.md entry is '${top:-none}', not $version (Tools/changelog.sh $version drafts it)"; fi
}

check_tree() {
  if [ -z "$(git status --porcelain)" ]; then ok "working tree is clean"
  else fail "working tree is not clean"; fi
  if [ "$(git branch --show-current)" = main ]; then ok "on main"; else fail "not on main"; fi
  if git fetch -q origin main 2>/dev/null; then
    if [ "$(git rev-parse HEAD)" = "$(git rev-parse FETCH_HEAD)" ]; then ok "main matches origin/main"
    else fail "HEAD is not origin/main (pull or push first)"; fi
  else fail "cannot fetch origin"; fi
  if git rev-parse -q --verify "refs/tags/$tag" >/dev/null || git ls-remote --exit-code --tags origin "$tag" >/dev/null 2>&1; then
    fail "tag $tag already exists"
  else ok "tag $tag is free"; fi
}

check_tools() {
  if security find-identity -p codesigning -v | grep -q "Developer ID Application:.*($TEAM)"; then
    ok "Developer ID Application certificate for $TEAM in the keychain"
  else fail "no 'Developer ID Application' identity for $TEAM in the keychain (security find-identity -p codesigning -v)"; fi
  if xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
    ok "notarytool profile $PROFILE works"
  else fail "notarytool profile $PROFILE missing or rejected (see the setup comment at the top of this script)"; fi
  if gh auth status >/dev/null 2>&1; then ok "gh is logged in"; else fail "gh is not logged in"; fi
  if xcrun --find stapler >/dev/null 2>&1 && command -v hdiutil >/dev/null; then ok "stapler and hdiutil found"
  else fail "stapler or hdiutil missing"; fi
}

check_changelog
check_tree
check_tools

if [ "$failed" -ne 0 ]; then
  echo "Not releasing $version: fix the ✗ lines above." >&2
  exit 1
fi

work="$root/build/release-$version"
app="$work/DerivedData/Build/Products/Release/EmptyRoom.app"
dmg="$work/EmptyRoom-$version.dmg"
notes="$work/appcast/EmptyRoom-$version.md"
build_number="$(git rev-list --count HEAD)"

if [ "$dry" -eq 1 ]; then
  cat <<EOF

Dry run: every check passed. A real run would:
  1. build Release into $work with Developer ID $TEAM, version $version, build $build_number
  2. notarize and staple the app, make $dmg, sign, notarize and staple it
  3. set MARKETING_VERSION to $version, commit "chore(release): $tag", tag $tag, push both
  4. create GitHub release $tag with the DMG and the CHANGELOG.md entry as its notes
  5. regenerate appcast.xml (same notes) and push it to $PAGES_BRANCH
EOF
  exit 0
fi

rm -rf "$work"
mkdir -p "$work/appcast"
changelog_entry > "$notes"

# --- build and sign --------------------------------------------------------------------------
# Sparkle's tools come from the package checkout, so resolve first.
xcodebuild -project EmptyRoom.xcodeproj -scheme EmptyRoom -derivedDataPath "$work/DerivedData" \
  -resolvePackageDependencies >/dev/null
sparkle_bin="$(find "$work/DerivedData/SourcePackages/artifacts" -type d -path '*sparkle/Sparkle/bin' | head -1)"
[ -x "$sparkle_bin/generate_appcast" ] || { echo "Sparkle tools not found in the package artifacts" >&2; exit 1; }
pubkey="$("$sparkle_bin/generate_keys" -p 2>/dev/null || true)"
[ -n "$pubkey" ] || { echo "No Sparkle EdDSA key in the keychain: run $sparkle_bin/generate_keys once, then retry" >&2; exit 1; }
echo "Sparkle public key: $pubkey"

xcodebuild -project EmptyRoom.xcodeproj -scheme EmptyRoom -configuration Release \
  -derivedDataPath "$work/DerivedData" build \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="Developer ID Application" DEVELOPMENT_TEAM="$TEAM" \
  OTHER_CODE_SIGN_FLAGS="--timestamp" ENABLE_HARDENED_RUNTIME=YES \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build_number" \
  SPARKLE_PUBLIC_ED_KEY="$pubkey"

codesign --verify --deep --strict --verbose=2 "$app"

# --- notarize the app, then the DMG --------------------------------------------------------
notarize() {
  xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$2"
}
ditto -c -k --keepParent "$app" "$work/EmptyRoom.zip"
notarize "$work/EmptyRoom.zip" "$app"

stage="$work/dmg"
mkdir -p "$stage"
ditto "$app" "$stage/EmptyRoom.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "EmptyRoom" -srcfolder "$stage" -ov -format UDZO "$dmg"
codesign --sign "Developer ID Application" --timestamp "$dmg"
notarize "$dmg" "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
spctl --assess --type execute -v "$stage/EmptyRoom.app"

# --- version commit, tag, release ---------------------------------------------------------
sed -i '' "s/MARKETING_VERSION = [0-9.]*;/MARKETING_VERSION = $version;/" EmptyRoom.xcodeproj/project.pbxproj
git add EmptyRoom.xcodeproj/project.pbxproj
git commit -q -m "chore(release): $tag"
git tag "$tag"
git push origin main "$tag"
gh release create "$tag" "$dmg" -R "$REPO" --title "$version" --notes-file "$notes" --verify-tag

# --- appcast, same notes -------------------------------------------------------------------
pages="$work/pages"
if git ls-remote --exit-code --heads origin "$PAGES_BRANCH" >/dev/null 2>&1; then
  git clone -q --branch "$PAGES_BRANCH" --single-branch "$(git remote get-url origin)" "$pages"
  cp "$pages/appcast.xml" "$work/appcast/" 2>/dev/null || true
else
  git init -q -b "$PAGES_BRANCH" "$pages"
  git -C "$pages" remote add origin "$(git remote get-url origin)"
fi
cp "$dmg" "$work/appcast/"
"$sparkle_bin/generate_appcast" --download-url-prefix "$APPCAST_BASE/$tag/" --embed-release-notes "$work/appcast"
cp "$work/appcast/appcast.xml" "$pages/appcast.xml"
git -C "$pages" add appcast.xml
git -C "$pages" commit -q -m "appcast: $version"
git -C "$pages" push -q origin "$PAGES_BRANCH"

echo "Released $tag: https://github.com/$REPO/releases/tag/$tag"
