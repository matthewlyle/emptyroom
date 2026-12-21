#!/bin/bash
# Drafts the top CHANGELOG.md entry for a release from what merged since the last tag.
#
#   Tools/changelog.sh [--stdout] [--ref <rev>] <version>
#
# Reads `git log v<last>..origin/main` (the whole history when there is no tag), keeps
# Conventional Commit feat (Added), perf (Changed) and fix (Fixed), and links each line to its
# PR. refactor, test, chore, ci, docs, build and style are left out. A minor release (X.Y.0)
# gets a title and summary placeholder for the owner to fill in; a patch release gets neither.
# Refuses when CHANGELOG.md already has an entry for <version>. --stdout prints the entry and
# leaves CHANGELOG.md alone. The entry shape is the Deploy section of .agents/workflow.md and
# is what Tools/release.sh extracts.
set -euo pipefail

usage() { echo "usage: Tools/changelog.sh [--stdout] [--ref <rev>] <version>" >&2; exit 2; }

stdout=0
ref=origin/main
while [ $# -gt 0 ]; do
  case "$1" in
    --stdout) stdout=1; shift ;;
    --ref) [ $# -ge 2 ] || usage; ref="$2"; shift 2 ;;
    -*) usage ;;
    *) break ;;
  esac
done
[ $# -eq 1 ] || usage
version="$1"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must be MAJOR.MINOR.PATCH, got '$version'" >&2; exit 2; }

cd "$(cd "$(dirname "$0")/.." && pwd)"
file=CHANGELOG.md

if [ -f "$file" ] && grep -Eq "^## ${version//./\\.}([: ]|\$)" "$file"; then
  echo "$file already has an entry for $version" >&2
  exit 1
fi
git rev-parse -q --verify "$ref^{commit}" >/dev/null || { echo "cannot resolve $ref (git fetch origin main)" >&2; exit 1; }

last="$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$ref" 2>/dev/null || true)"
range="${last:+$last..}$ref"

added=""; changed=""; fixed=""
while IFS=$'\t' read -r sha subject; do
  [[ "$subject" =~ ^([a-z]+)(\([^\)]*\))?(!)?:\ (.+)$ ]] || continue
  type="${BASH_REMATCH[1]}"
  text="${BASH_REMATCH[4]}"
  case "$type" in feat|perf|fix) ;; *) continue ;; esac
  pr=""
  if [[ "$text" =~ ^(.*)\ \(#([0-9]+)\)$ ]]; then
    text="${BASH_REMATCH[1]}"; pr="${BASH_REMATCH[2]}"
  else
    pr="$(gh api "repos/{owner}/{repo}/commits/$sha/pulls" -q '.[0].number // empty' 2>/dev/null || true)"
  fi
  line="- $(tr '[:lower:]' '[:upper:]' <<<"${text:0:1}")${text:1}${pr:+ (#$pr)}"
  case "$type" in
    feat) added+="$line"$'\n' ;;
    perf) changed+="$line"$'\n' ;;
    fix) fixed+="$line"$'\n' ;;
  esac
done < <(git log --first-parent --format=$'%H\t%s' "$range")

entry=""
if [[ "$version" =~ \.0$ ]]; then
  entry+="## $version: TITLE ($(date +%F))"$'\n\n'
  entry+="SUMMARY: two or three sentences in your words about what you can do now that you couldn't before."$'\n'
else
  entry+="## $version ($(date +%F))"$'\n'
fi
section() { [ -z "$2" ] || entry+=$'\n'"### $1"$'\n'"$2"; }
section Added "$added"
section Changed "$changed"
section Fixed "$fixed"

if [ "$stdout" -eq 1 ]; then printf '%s' "$entry"; exit 0; fi

# Insert before the first existing "## " heading (keeping any "# Changelog" preamble), else append.
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
if [ -f "$file" ] && grep -q '^## ' "$file"; then
  ENTRY="$entry" awk '/^## / && !done { printf "%s\n", ENVIRON["ENTRY"]; done=1 } { print }' "$file" > "$tmp"
elif [ -f "$file" ]; then
  { cat "$file"; echo; printf '%s' "$entry"; } > "$tmp"
else
  { echo "# Changelog"; echo; printf '%s' "$entry"; } > "$tmp"
fi
mv "$tmp" "$file"
echo "Drafted $version at the top of $file (${last:+since $last, }$(git rev-list --count --first-parent "$range") commits): edit it, then open docs(release): v$version"
