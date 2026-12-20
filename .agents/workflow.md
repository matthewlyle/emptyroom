# EmptyRoom: agent workflow

What the shared `work-issue` and `github-issue` skills (`skills/` in `matthewlyle/tracker`) need
to know about this repo. The process lives there; only what's specific to EmptyRoom lives here.
EmptyRoom is a Mac-only raw editor for two people, described in `PLAN.md`: read it before any
issue. When an issue and `PLAN.md` disagree, the issue wins, and the PR updates `PLAN.md`.

## Repo

- GitHub `matthewlyle/emptyroom`, owned by `matthewlyle`, private; checkout `~/src/emptyroom`;
  worktrees under `~/.herdr/worktrees/emptyroom/`. Agents run on mini as `matt`.
- `~/src/emptyroom` is the owner's checkout. Agents only `git fetch` and `git worktree add` there:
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
  `~/.cache/emptyroom-fixtures`: the Sony ILCE-7M2 ARW from raw.pixls.us, CC0).
- Each agent's app data is its own: Debug builds run with
  `EMPTYROOM_DATA_DIR=/tmp/emptyroom-<n>` (`<n>-review` for the reviewer), so caches, settings
  and imported presets never touch the owner's.
- Mac UI looks take turns on mini's one screen through `Tools/mac-probe.sh`, which waits for the
  one running.

## Build, check, look

- Verify: `swift test --package-path EmptyRoomKit` and
  `xcodebuild -project EmptyRoom.xcodeproj -scheme EmptyRoom -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO test`.
- Render changes are checked against golden images: `Tools/render-check.sh` renders every
  fixture with every case in `EmptyRoomKit/Tests/Golden/` and prints the difference from the
  stored image. A PR that changes a golden says why in its body and shows before and after.
- Lightroom compare: goldens only compare EmptyRoom with itself; `Tools/lightroom-compare.sh`
  measures it against Lightroom. The owner exports `~/EmptyRoom Lightroom Kit/` through Lightroom
  once (`Tools/lightroom-kit.sh` builds it; its `README.txt` has the steps), and the exports stay
  in `~/EmptyRoom Lightroom Kit/exports/`, never in git. Cases live in `Tools/lightroom-cases.json`;
  a case counts as built once every key it sets is in `AdjustmentGroups.all`, so a PR that adds
  a tool needs no edit there. A tools PR (tone curve, color mixer, grading, detail, effects,
  crop, presets), once exports exist, runs the compare on `origin/main` and on the branch and puts
  both tables in the PR body (cases of its tool before: `not built`, after: a ΔE), plus the
  contact sheet from `~/EmptyRoom Lightroom Kit/compare/`. Mean ΔE2000 ≤ 2 passes, ≤ 3 is close;
  worse is a Fix unless the issue says why. Verdicts use each case's **effect ΔE** (what it
  changes from `default`, EmptyRoom vs Lightroom; the total for `default`), with the tool-specific
  measures for vignette, sharpening, noise reduction, texture and grain; results go to
  `~/EmptyRoom Lightroom Kit/compare/<branch or sha>/`.
  Three rules for any PR that changes renders: (1) show the per-case change against
  `Tools/lightroom-baseline.csv` (the script prints it and exits non-zero when a case gets
  worse by more than 0.3) and update the baseline in the PR; (2) the held-back `owner-*` photos
  must not get worse; (3) a fix is not fitted to the held-back photos: tune on the fixtures,
  and the owner-photo numbers are only reported. Until exports exist,
  `Tools/lightroom-compare.sh --fake` proves the compare still runs (every case reads 0.00).
  Agents read `~/EmptyRoom Lightroom Kit/` and never write to it except by those two scripts.
- Look: `Tools/mac-probe.sh <n> <TestClass>` builds the worktree ad-hoc signed as
  `gg.mld.emptyroom.agent`, runs a UI test that opens the fixtures, and exports its screenshots to
  `/tmp/<n>-mac-shots`. Never `screencapture`, never launch a build by hand, never touch the
  owner's running app.
- Screenshots for a PR: every visible change has before (`origin/main`) and after (the branch)
  Mac images from `Tools/mac-probe.sh`.
- Start the app in a known state with the debug launch arguments from #1 (`-fixture`,
  `-settings`, `-panel`); every screenshot, snapshot and **Try it** step starts that way.
- View snapshots: each panel and sheet has a snapshot test drawn offscreen from a fixed fixture
  and settings, compared to a stored image in `EmptyRoomTests/Snapshots/`. They run in parallel
  and need no screen; the Mac probe is only for real interaction and Liquid Glass's true look.
- UI tests find controls by accessibility identifier and run Xcode's accessibility audit on
  every screen they open.
- Design: `DESIGN.md` is the spec. The reviewer checks each UI PR's screenshots against it and
  quotes the rule a mismatch breaks. A PR that changes `DESIGN.md` is Human.
- Speed budgets, measured with signposts on the fixtures on mini; a PR that misses one is a Fix:
  - slider drag holds the display's refresh rate (no dropped frames over a 5 s drag),
  - switching photos shows the embedded preview within 50 ms and the render within 150 ms,
  - 500 thumbnails within 2 s, hover preset preview within 100 ms,
  - full-resolution a7 II JPEG export within 1.5 s.
- The owner looks only at `review: design` picks and one tour per milestone; neither blocks
  other issues.
- Agents can't check: how close a render looks to Lightroom on the owner's own photos, how it
  feels on the owner's display, SD-card import with a real card, the server share, Developer ID
  signing and notarization. These go under **Not checked:** with steps, starting with
  `0. open <worktree>/EmptyRoom.xcodeproj, quit any running EmptyRoom, ⌘R`.
- Checks line: `EmptyRoomKit tests, app tests, render check, snapshots, accessibility audit, speed, Mac probe` (drop what didn't run).

## Render properties

- `EmptyRoomKit/Tests/EmptyRoomKitTests/RenderPropertyTests.swift` states what render operations
  must do, independent of any reference app. It runs synthetic linear-light patches (a gray ramp
  from 0 to 16×, mid-gray 0.18) through the real adjustment groups and asserts: Exposure +1
  doubles linear values within 0.5% before the output transform; R = G = B stays neutral
  (CIELAB |a*|, |b*| < 0.5) through every tone tool at its minimum and maximum; every tone
  tool is monotonic over the ramp; the ΔE2000 helper reproduces Sharma, Wu and Dalal's 34 test
  pairs to 4 decimals. It runs with `swift test --package-path EmptyRoomKit`.
- A render PR keeps these green and adds the properties of the tool it touches (for example,
  Contrast leaves 0.18 unchanged). A property the pipeline fails today is wrapped in
  `withKnownIssue("#<n>")` naming the issue that fixes it, and the fixing PR removes the wrapper.

## Milestone tour

- When a milestone's last issue merges, the lead makes one tour for the owner: a contact sheet
  of every screen the milestone changed (`Tools/contact-sheet.sh <milestone>`, from the Mac
  probe) and one screen recording under 30 s, posted as a comment on the milestone's last PR
  and reported with `report --owner`. Anything the owner dislikes becomes a new issue; the
  next milestone carries on meanwhile.

## Commits, PRs, merging

- Commit: a Conventional Commit whose scope is the area (`feat(presets): …`), `Fixes #<n>` in
  the body. The PR title is the same line.
- Merge: `gh pr merge <pr> -R matthewlyle/emptyroom --squash`. A milestone PR uses `--rebase`.
- A PR that changes the sidecar format (`EmptyRoomKit/Sources/EmptyRoomKit/Sidecar/`) is Human:
  edits saved by an older build must still open.

## Deploy

- Nothing to deploy: merging ships nothing. Releases are built and notarized only when the owner
  asks.
- A version is a release, never a merge. Releases normally come at milestones and bump the minor
  version (`0.2.0`); a release between milestones bumps the patch version (`0.2.1`). The tag is
  `v<version>`.
- Every release has an entry at the top of `CHANGELOG.md`, drafted by the lead when the owner
  asks for a release, from the issues and PRs merged since the last tag
  (`git log v<last>..origin/main`). It lands as its own PR, `docs(release): v<version>`, which
  is Human: the owner edits it before it merges and before the tag. Shape:

  ```markdown
  ## 0.2.0: Open and edit (2026-12-19)

  Two or three sentences in the owner's words about what you can now do that you couldn't
  before. A screenshot from the milestone's contact sheet if one says it better.

  ### Added
  - Each user-visible change, one line, linking its PR (#12).
  ### Changed
  ### Fixed
  ```

  The title is the milestone name; a patch release has no title and no summary, only the list.
  Leave out headings with nothing under them, and anything no user would notice (refactors,
  tests, tooling).
- Published as the GitHub release for the tag, whose notes are that version's entry, unchanged.

## Issues

- Areas: `Browser`, `Editor`, `Adjustments`, `Presets`, `LUTs`, `History`, `Crop`, `Export`,
  `Import`, `Render`, `Release`, or `App-wide`. Example:
  `Presets: VSCO tone curves render flatter than Lightroom`.
- Topic labels: `enhancement`, `bug`, `accessibility`, `performance`, `design`.
- Where: `` - Mac — Screen › element — `EmptyRoom/path/File.swift:123` ``.
- Steps start from a fresh launch with the fixtures folder open, and name the input method
  (pointer, keyboard, VoiceOver) and, where it matters, Reduce Motion or Reduce Transparency.
- Criteria like "⌘Z after a preset restores the previous settings", "the a7 II fixture with
  `Contrast2012 = 50` matches its golden within ΔE 2", "reopening the photo after quitting shows
  the same history".
- Reproduced label: `verified: app`.
