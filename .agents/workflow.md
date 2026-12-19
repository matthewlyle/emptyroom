# Darkroom: agent workflow

What the shared `work-issue` and `github-issue` skills (`skills/` in `matthewlyle/tracker`) need
to know about this repo. The process lives there; only what's specific to Darkroom lives here.
Darkroom is a Mac-only raw editor for two people, described in `PLAN.md`: read it before any
issue. When an issue and `PLAN.md` disagree, the issue wins, and the PR updates `PLAN.md`.

## Repo

- GitHub `matthewlyle/darkroom`, owned by `matthewlyle`, private; checkout `~/src/darkroom`;
  worktrees under `~/.herdr/worktrees/darkroom/`. Agents run on mini as `matt`.
- `~/src/darkroom` is the owner's checkout. Agents only `git fetch` and `git worktree add` there:
  they never check out, pull, commit, build or edit in it.
- Never write to a photo you didn't create: originals are read-only to the app and to agents.
  `~/Photos`, `/Volumes/Media` and the owner's Inbox are off limits; use the test fixtures.
- The bundled presets are paid packs: they are copied in at build time from
  `~/Photos/LR Presets` and never committed.
- Off limits unless the issue is about them: `.github/workflows/`, signing and notarization
  settings, `Tools/release.sh`.

## Per issue

- Worker task: `Issue <n>.` Reviewer task: `PR <pr>, issue <n>.`
- Worktree setup: `Tools/fixtures.sh` (downloads the sample raws once into
  `~/.cache/darkroom-fixtures`: Sony ILCE-7M3 and DSC-RX100M3 ARWs from raw.pixls.us, CC0).
- Each agent's app data is its own: Debug builds run with
  `DARKROOM_DATA_DIR=/tmp/darkroom-<n>` (`<n>-review` for the reviewer), so caches, settings
  and imported presets never touch the owner's.
- Mac UI looks take turns on mini's one screen through `Tools/mac-probe.sh`, which waits for the
  one running.

## Build, check, look

- Verify: `swift test --package-path DarkroomKit` and
  `xcodebuild -project Darkroom.xcodeproj -scheme Darkroom -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test`.
- Render changes are checked against golden images: `Tools/render-check.sh` renders every
  fixture with every case in `DarkroomKit/Tests/Golden/` and prints the difference from the
  stored image. A PR that changes a golden says why in its body and shows before and after.
- Look: `Tools/mac-probe.sh <n> <TestClass>` builds the worktree ad-hoc signed as
  `gg.mld.darkroom.agent`, runs a UI test that opens the fixtures, and exports its screenshots to
  `/tmp/<n>-mac-shots`. Never `screencapture`, never launch a build by hand, never touch the
  owner's running app.
- Screenshots for a PR: every visible change has before (`origin/main`) and after (the branch)
  Mac images from `Tools/mac-probe.sh`.
- Agents can't check: how close a render looks to Lightroom on the owner's own photos, how it
  feels on the owner's display, SD-card import with a real card, the server share, Developer ID
  signing and notarization. These go under **Not checked:** with steps, starting with
  `0. open <worktree>/Darkroom.xcodeproj, quit any running Darkroom, ⌘R`.
- Checks line: `DarkroomKit tests, app tests, render check, Mac probe` (drop what didn't run).

## Commits, PRs, merging

- Commit: a Conventional Commit whose scope is the area (`feat(presets): …`), `Fixes #<n>` in
  the body. The PR title is the same line.
- Merge: `gh pr merge <pr> -R matthewlyle/darkroom --squash`. A milestone PR uses `--rebase`.
- A PR that changes the sidecar format (`DarkroomKit/Sources/DarkroomKit/Sidecar/`) is Human:
  edits saved by an older build must still open.

## Deploy

- Nothing to deploy: merging ships nothing. Releases are built and notarized only when the owner
  asks.

## Issues

- Areas: `Browser`, `Editor`, `Adjustments`, `Presets`, `LUTs`, `History`, `Crop`, `Export`,
  `Import`, `Render`, `Release`, or `App-wide`. Example:
  `Presets: VSCO tone curves render flatter than Lightroom`.
- Topic labels: `enhancement`, `bug`, `accessibility`, `performance`, `design`.
- Where: `` - Mac — Screen › element — `Darkroom/path/File.swift:123` ``.
- Steps start from a fresh launch with the fixtures folder open, and name the input method
  (pointer, keyboard, VoiceOver) and, where it matters, Reduce Motion or Reduce Transparency.
- Criteria like "⌘Z after a preset restores the previous settings", "the a7 III fixture with
  `Contrast2012 = 50` matches its golden within ΔE 2", "reopening the photo after quitting shows
  the same history".
- Reproduced label: `verified: app`.
