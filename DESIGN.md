# EmptyRoom: design spec

The spec every UI PR is checked against. Each rule is a **pass/fail** statement a reviewer can
check from a screenshot (**S**) or by trying it (**T**). Rule ids (`TOK-3`, `CMP-SL-2`) are what a
review quotes. When a rule and `PLAN.md` disagree, the rule wins and the PR updates `PLAN.md`;
a PR that changes this file is Human.

Scope: macOS 27, SwiftUI, dark only. The editing core has no UI; nothing here applies to
`EmptyRoomKit`.

## 0. Sources

Read for this spec (linked, not copied):

| Source | Used for |
|---|---|
| [HIG: Materials](https://developer.apple.com/design/human-interface-guidelines/materials) | Glass only for the navigation/control layer, never content; legibility |
| [HIG: Sliders](https://developer.apple.com/design/human-interface-guidelines/sliders) | Value display, min/max, step behaviour |
| [Adopting Liquid Glass](https://developer.apple.com/documentation/TechnologyOverviews/adopting-liquid-glass) | Concentric shapes, fallbacks, accessibility |
| [Applying Liquid Glass to custom views](https://developer.apple.com/documentation/SwiftUI/Applying-Liquid-Glass-to-custom-views) | `glassEffect`, `GlassEffectContainer`, `.interactive()` |
| [WWDC25 219 Meet Liquid Glass](https://developer.apple.com/videos/play/wwdc2025/219) | Lensing, regular vs clear, no glass on glass |
| [WWDC25 356 Get to know the new design system](https://developer.apple.com/videos/play/wwdc2025/356) | Hierarchy, concentricity, tinting sparingly |
| [WWDC25 323 Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/323) | `glassEffect(_:in:)`, containers, `glassEffectID` morphs, toolbar and scroll-edge behaviour |
| [Photomator user guide](https://support.pixelmator.com/photomator-user-guide/get-started/interface-overview) | Floating-tool editor layout, slider rows |
| [Lightroom Classic Develop module](https://helpx.adobe.com/lightroom-classic/desktop/process-and-develop-photos/develop-module-tools.html) | Panel order, history/snapshots, reset behaviour |
| [Lightroom Classic shortcuts](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html) | Shortcut vocabulary |
| [Capture One features](https://www.captureone.com/en/features) | Tool-tab density, slider value fields |
| [WWDC26 269 What's new in SwiftUI](https://developer.apple.com/videos/play/wwdc2026/269) | macOS 27's refreshed glass, interactive glass tuned for the pointer, inactive-window dimming (`appearsActive`) |
| [WWDC26 250 Principles of great design](https://developer.apple.com/videos/play/wwdc2026/250) | Hierarchy and restraint |
| [WWDC23 10158 Animate with springs](https://developer.apple.com/videos/play/wwdc2023/10158) | Springs by duration and bounce; interruptible motion |
| [WWDC24 10145 Enhance your UI animations and transitions](https://developer.apple.com/videos/play/wwdc2024/10145) | Zoom transitions, interruptible SwiftUI animation |
| [WWDC18 803 Designing fluid interfaces](https://developer.apple.com/videos/play/wwdc2018/803) | Motion follows the hand; redirectable at any moment |
| [Animations on the Web](https://animations.dev) (Emil Kowalski) | When not to animate, frequency rule, exits faster than entries, no bounce by default |
| [Invisible details of interaction design](https://rauno.me/craft/interaction-design) (Rauno Freiberg) | Instant response for frequent actions, motion that explains space |

macOS 27 keeps the Liquid Glass APIs of macOS 26 and refreshes their look (WWDC26 269). Where
macOS 27 adds an API, the PR using it quotes the documentation and, if it contradicts a rule
here, proposes the change to this file.

`Design/Mockups/index.html` is a browser mockup of this spec (open it with
`python3 -m http.server` in that folder; its photos are local only). It approximates glass with
a blur; the app's real glass is the reference, the mockup only shows layout, density and motion.

[INFERENCE] Values below (sizes, durations, opacities) are the spec's own choices, tuned against
the references in `Design/References/README.md`; they are not quoted from Apple.

## 1. Principles

1. **The photo is the interface.** It fills the window edge to edge; panels float over it and
   never push it. (S: no opaque chrome or divider beside the photo.)
2. **Glass is for controls only.** The photo and thumbnails are content and never get glass.
3. **One accent, used for state.** Everything else is gray. Color on screen belongs to the photo.
4. **Every control is reachable by keyboard and has an accessibility identifier.**
5. **Quiet until needed.** Secondary controls (section switches and resets, slider resets)
   appear on hover or when they hold a non-default value, so a panel at rest shows only labels,
   values and tracks.
6. **Fast things are instant.** What a person does hundreds of times a session (arrow keys,
   `\`, hovering presets, dragging) never animates; motion is kept for moments that explain
   where something went.

## 1.1 Building blocks

The spec is implemented as tokens plus a small set of components, so the look can change in
one place later. Keep it to what's below; no theming system.

- **Tokens:** `EmptyRoom/Design/Tokens.swift` holds `Palette`, `TextStyle`, `Spacing`, `Radius`,
  `Glass` (the four levels of §2.5 as view modifiers) and `Motion` (§7). Nothing else defines a
  color, size, font, radius, glass or animation.
- **Components:** one file each in `EmptyRoom/Design/Components/`, one per §4 entry:
  `SliderRow`, `SectionHeader` (with `AdjustmentSection`), `FloatingPanel`, `ToolbarCapsule` +
  `ToolbarButton`, `FilmstripCell`, `SheetScaffold`, `PresetRow`, `HistoryRow`, `Pill`. Each
  takes data and actions, never reads app state, and has a `#Preview` showing every §5 state.
- **Features compose components.** A feature view (Adjustments, Presets, Export, …) arranges
  components and binds them to the model; it adds no padding, color, font or animation of its
  own. A need the components don't cover changes a component (or adds one) and this file, in
  the same PR.
- **Gallery:** a Debug-only window (`-panel gallery`) lists every component in every state, on
  a bright and a dark photo. The snapshot tests render the gallery, so a token change shows up as
  one reviewed snapshot diff.
- **BLD-1** No literal number, color, font or `Animation` in a feature view. (code)
- **BLD-2** A new component lands with its `#Preview`, its gallery entry and its snapshot. (code)

## 2. Tokens

All tokens live in one file, `EmptyRoom/Design/Tokens.swift`, as static constants. A view that
uses a literal number or color where a token exists fails review.

### 2.1 Color (dark only)

The app sets `.preferredColorScheme(.dark)` at the root and `NSApp.appearance = .darkAqua`.
Use semantic system colors so Increase Contrast adapts; fixed hexes only where listed.

| Token | Value / API | Use |
|---|---|---|
| `canvas` | `Color.black` | Behind the photo, letterbox |
| `panelFill` | `Color(white: 0.14)` with a `separator` 1 pt border | Panels in the docked canvas layout, and every Panel under Reduce Transparency |
| `textPrimary` | `.primary` | Labels, values |
| `textSecondary` | `.secondary` | Section captions, units, hints |
| `textTertiary` | `.tertiary` | Disabled text only |
| `accent` | `Color.accentColor` (system, follows user setting) | Selection ring, active tool, slider fill, focus |
| `track` | `Color.white.opacity(0.18)` | Slider track, unfilled |
| `hoverFill` | `Color.white.opacity(0.08)` | Row hover |
| `pressedFill` | `Color.white.opacity(0.14)` | Row press |
| `separator` | `Color.white.opacity(0.10)` | Hairlines inside panels |
| `clipHighlight` | `#FF3B30` over the photo at 70% | Highlights clipping overlay |
| `clipShadow` | `#0A84FF` over the photo at 70% | Shadows clipping overlay |
| `destructive` | `.red` | Delete snapshot / preset only |

- **TOK-C1** No color outside this table, except the photo, histogram channels (R/G/B at 60%
  opacity, luminance in white) and the preset thumbnails. (S)
- **TOK-C2** No tint on glass panels in the default state. Tint (`.tint(accent.opacity(0.3))`) only
  on an *active* toggle button. (S)
- **TOK-C4** Accent-colored *text* never sits directly on glass over the photo, where a blue sky
  makes it unreadable: selected tabs use `textPrimary` on a raised fill, and accent marks state
  with a fill, dot, check or ring. History's current step and an applied preset are the
  exceptions (accent text plus a dot or check), each checked by TOK-C3. (S)
- **TOK-C3** Text on a panel meets 4.5:1 against the panel's rendered background, measured on a
  screenshot over a white photo and over a black photo. (S)

### 2.2 Type scale

System font (SF Pro) only. Sizes are SwiftUI text styles so Dynamic Type-style user settings
apply; no custom fonts.

| Token | API | Use |
|---|---|---|
| `title` | `.headline` | Sheet titles |
| `sectionHeader` | `.subheadline.weight(.semibold)` | Adjustment section header |
| `label` | `.callout` | Slider labels, list rows |
| `value` | `.callout.monospacedDigit()` | Slider value, numeric fields |
| `caption` | `.caption` | Hints, units, filmstrip file name |
| `button` | `.callout.weight(.medium)` | Toolbar and sheet buttons |

- **TOK-T1** Every number that can change while dragging uses `.monospacedDigit()` so the layout
  doesn't jitter. (S: value field width constant across a drag.)
- **TOK-T2** No weight above `.semibold`; no all-caps text; no text smaller than `.caption`.

### 2.3 Spacing

4 pt grid. `Spacing` constants:

| Token | pt |
|---|---|
| `xs` | 4 |
| `s` | 8 |
| `m` | 12 |
| `l` | 16 |
| `xl` | 24 |
| `window` | 16 (gap between a floating panel and the window edge) |

- **TOK-S1** Every padding and gap is one of these values. (S/T: view inspector or code.)
- **TOK-S2** Panel inner padding is `m` (12); row gap inside a section is `s` (8); gap between
  sections is `l` (16).
- **TOK-S3** The minimum hit target of any control is 24 × 24 pt (28 pt tall for slider rows).

### 2.4 Corner radii

Shapes are concentric with their container: inner radius = outer radius − padding. Use
`ConcentricRectangle` / `.containerShape` where available, else the values below.

| Token | pt | Use |
|---|---|---|
| `panel` | 20 | Floating panels, sheets |
| `control` | 10 | Buttons, text fields, preset rows |
| `thumb` | 6 | Filmstrip cells, preset thumbnails |
| `capsule` | `Capsule()` | Toolbar, segmented tabs, toggles |

- **TOK-R1** A child inside a rounded container with `m` padding has radius `20 − 12 = 8`
  where it touches the container's corner (S: corners look parallel, no visible tight gap
  at the corner).
- **TOK-R2** Photo corners are square when the photo is edge to edge; the crop frame has square
  corners.

### 2.5 Glass levels

| Level | API | When | Never |
|---|---|---|---|
| **Panel** | `.glassEffect(.regular, in: .rect(cornerRadius: 20))` | Adjustments, Presets/History/Snapshots, Filmstrip, Export/Import/Settings sheet backgrounds that float over content | Over another glass element |
| **Control** | `.glassEffect(.regular.interactive(), in: .capsule)` (or `.buttonStyle(.glass)`) | Toolbar buttons, floating buttons over the photo | Inside a Panel |
| **Prominent** | `.buttonStyle(.glassProminent)` | One primary action per sheet (Export, Import) | More than one per window |
| **Clear** | `.glassEffect(.clear, …)` | Only the before/after split-line handle and histogram overlay over the photo | Anywhere text longer than a label is |

- **TOK-G1** Group glass shapes that sit within 40 pt of each other in one
  `GlassEffectContainer(spacing:)` so they blend and morph together. (T)
- **TOK-G2** No glass inside glass: controls inside a Panel use `.buttonStyle(.bordered)` /
  plain fills from §2.1, not `.glass`. (S: no nested lensing edges.)
- **TOK-G3** The photo, thumbnails, preset previews and histogram plot have no glass. (S)
- **TOK-G4** No custom blur, `Material` or opacity hack to imitate glass. (code)

## 3. Layout

```
┌───────────────────────────────────────────────────────────────┐
│ [Presets/History/Snapshots]   (toolbar, top centre)  [Adjust]  │
│  left panel 280 pt             photo edge to edge     right 300 │
│                                                       panel     │
│                        filmstrip (bottom, 96 pt)                 │
└───────────────────────────────────────────────────────────────┘
```

- **LAY-1** Left panel 280 pt wide, right panel 300 pt wide, both inset `window` (16) from the
  window edge and from the toolbar/filmstrip, full height between them, scrolling inside. (S)
- **LAY-2** Toolbar is one capsule, horizontally centred in the window, 16 pt from the top, 44 pt
  tall. (S)
- **LAY-3** Filmstrip is a Panel, 96 pt tall, spans the window less `window` inset each side,
  16 pt from the bottom. (S)
- **LAY-4** Window minimum size 1100 × 700. At minimum width the photo still has ≥ 400 pt
  visible between panels. (T)
- **LAY-5** The photo is fitted ("fit") inside the whole window, not inside the gap between
  panels; panels overlay it. Its default position is centred on the window. (S)
- **LAY-6** Tab hides all panels and the toolbar and filmstrip; Tab again restores them in
  place. Hidden state persists across photos, not across launches. (T)
- **LAY-7** The title bar is transparent, with traffic lights over the photo. No title text. (S)
- **LAY-8** Two layouts, switched by the toolbar's Docked Canvas Layout button
  (`toolbar-layout`, accent-tinted when canvas is active) or View › Layout, and remembered across
  launches. **Glass overlay** (default) is LAY-1 to LAY-5. **Docked canvas** keeps the panels,
  toolbar and filmstrip where they are but draws the panels with `panelFill`, not glass, and
  fits the photo into the canvas between them: inset 16 + 280 + 16 on the left,
  16 + 300 + 16 on the right, 16 + 96 + 16 at the bottom (when a folder has photos) and
  16 + 44 + 12 at the top. The area behind and around the photo stays `canvas`. The photo, crop
  overlay and before/after split share that inset. Tab (LAY-6) hides the panels and the photo
  grows to the whole window. Switching layouts changes no photo, setting, selection, tab,
  collapsed section, compare or crop state. (S, T)

## 4. Components

### 4.1 Slider row (Adjustments)

```
Exposure                         +0.35   ⟲
━━━━━━━━━━●━━━━━━━━━━━━━━━━━━━━━━━━
```

- **CMP-SL-1** Row = label (`label`, `textPrimary`, leading), value field (`value`, trailing,
  min width 48 pt, right-aligned), reset button (`⟲`, 16 pt symbol
  `arrow.counterclockwise`, 24 pt hit target), then the track on a second line.
  Row height 44 pt. (S)
- **CMP-SL-2** Track height 4 pt, thumb 16 pt circle, white, with the system slider shadow. The
  filled part (from the default value, not from the left, when the range is bipolar) uses
  `accent`; unfilled uses `track`. (S)
- **CMP-SL-3** Reset button is hidden while the value equals the default, shown on row hover or
  when the value differs. (T)
- **CMP-SL-4** A changed value shows its value in `textPrimary` with an `accent` 4 pt dot left of
  the label; an unchanged one shows `textSecondary` and no dot. (S)
- **CMP-SL-5** Click the value field to type: it becomes a text field with all text selected;
  ⏎ commits, ⎋ cancels, Tab commits and moves to the next row's field. The value clamps to the
  range; out-of-range input clamps and does not error. (T)
- **CMP-SL-6** Double-click the track, the thumb or the label resets the row to its default. One
  reset is one history step labelled `<Label> reset`. (T)
- **CMP-SL-7** When the track has keyboard focus: ← → nudge by the step, ⇧← ⇧→ nudge by 10 ×
  step, ⌥← ⌥→ nudge by step ÷ 10 (minimum 1 display unit), Home/End jump to min/max, ⌫ resets.
  Steps: Exposure 0.05 EV; Temperature 50 K; Tint 1; −100…+100 sliders 1; 0…100 sliders 1;
  radius 0.1; Hue 1. Display unit = the step. (T)
- **CMP-SL-8** One continuous drag (or one held-arrow burst) is one history step, committed on
  mouse-up / 400 ms after the last key. The step label is `<Label> <signed value>`. (T)
- **CMP-SL-9** Focus ring: 2 pt `accent` ring around the thumb, only for keyboard focus. (S)
- **CMP-SL-10** Values show the Lightroom scale and format: `+0.35` for exposure (2 decimals),
  `+15` for −100…100 (signed integer), `5200` K for temperature, `0` for zero; always signed when
  bipolar. (S)
- **CMP-SL-11** Temperature and tint tracks show a gradient (blue→yellow, green→magenta) at 60%
  opacity as the unfilled track; no other slider has a gradient. (S)
- **CMP-SL-12** Accessibility: each slider is an `accessibilityAdjustableAction` element with
  label = name and value = displayed value; identifier `slider.<settingKey>`. (T, audit)

### 4.2 Section header (Adjustments)

- **CMP-SH-1** Header row 32 pt tall: disclosure chevron (`chevron.right`, rotates 90° when open),
  title (`sectionHeader`), spacer, section reset (`arrow.counterclockwise`), on/off switch
  (small `Toggle` with `.toggleStyle(.switch)`, `.controlSize(.mini)`). The reset and switch
  appear on header hover and stay visible while the section is off (switch) or changed (reset),
  so a resting panel has no column of blue switches. (S)
- **CMP-SH-2** Clicking anywhere on the header except the reset and switch toggles collapse. Option-click
  collapses all others and opens this one (solo mode). Open/closed state persists across
  launches. (T)
- **CMP-SH-3** Switch off: the section's controls are `textTertiary` and non-interactive, the
  render ignores the section, the settings are kept. The header shows `(off)` nowhere; the switch
  state is the only indicator. (S/T)
- **CMP-SH-4** Section reset sets every setting in the section to its default as one history
  step `<Section> reset`; it is disabled when nothing differs. (T)
- **CMP-SH-5** Section order: White Balance, Light, Presence, Tone Curve, Color Mixer, Color
  Grading, Detail, Effects, LUT, in that order; Calibration has no section. Default open: White
  Balance and Light. (S)
- **CMP-SH-6** `separator` hairline between sections, inset `m`. (S)

### 4.3 Panel

- **CMP-PN-1** Panel = Panel glass level (§2.5), `panel` radius, `m` inner padding, content
  scrolls under a 12 pt fade at top and bottom edges (`.scrollEdgeEffectStyle(.soft, for: .vertical)`). (S/T)
- **CMP-PN-2** The panel header (tab control or title) is part of the glass, not a separate
  bar; a `separator` hairline below it appears only when content is scrolled. (S)
- **CMP-PN-3** Left panel tabs (Presets / History / Snapshots) are a capsule segmented control,
  28 pt tall, full panel width minus padding; the selected segment is a raised `pressedFill`
  knob with `textPrimary` text that slides between segments (§7); the unselected are
  `textSecondary`. (S)
- **CMP-PN-4** Panels do not move or resize by dragging in v1. Hide with Tab only. (T)
- **CMP-PN-5** Panel and floating-control shadows are the system's own; no custom shadow. (code)

### 4.4 Toolbar

- **CMP-TB-1** Buttons left to right: Back to folder (`chevron.backward`), divider, Before/After
  (`rectangle.split.2x1`), Crop (`crop`), Histogram (`chart.bar`), divider, Export
  (`square.and.arrow.up`). Icons 17 pt, SF Symbols, `.medium` weight, hit target 36 × 32. (S)
- **CMP-TB-2** Toggle buttons (Before/After, Crop, Histogram) are active when their state is on:
  `accent` icon and `.tint(accent.opacity(0.3))` fill. Inactive icons are `textPrimary`. (S)
- **CMP-TB-3** Every button has a `.help("…")` tooltip including its shortcut, shown after 1.0 s
  hover, and an accessibility label. (T)
- **CMP-TB-4** Toolbar buttons are `GlassEffectContainer` members of one Control capsule; they
  do not have individual glass backgrounds. (S)
- **CMP-TB-5** Back to folder (⌘[) returns to the folder grid, keeping the selection; Export
  opens the Export sheet (⌘E) and is disabled (not hidden) with no photo. (T)

### 4.5 Filmstrip cell

- **CMP-FS-1** Cell 80 × 80 pt thumbnail (aspect-fit, letterboxed with `canvas`), `thumb`
  radius, 8 pt gap, file name beneath at `caption`, one line, truncating in the middle. (S)
- **CMP-FS-2** Current photo: 2 pt `accent` ring outside the thumbnail, 2 pt gap. Selected (multi):
  2 pt `accent` ring at 60% opacity, no gap. Both: the current ring wins. Hover: `hoverFill`
  behind the cell. (S)
- **CMP-FS-3** An edited photo shows a 14 pt `slider.horizontal.3` badge at the cell's
  bottom-trailing corner, 6 pt inset, `textSecondary` on a 40% black capsule. No ratings, flags
  or colors. (S)
- **CMP-FS-4** ← → move current photo by one and scroll it into view, centred when possible.
  Home/End first/last. Click selects one; ⌘-click toggles; ⇧-click selects the range from the
  current photo. ⌘A selects all. (T)
- **CMP-FS-5** The embedded preview shows within 50 ms of arrow press; a thumbnail with no preview
  yet shows a `canvas` placeholder, never a spinner. (T)
- **CMP-FS-6** The strip scrolls horizontally with trackpad or wheel; no scroll bars drawn. (S)

### 4.6 Sheet

- **CMP-SHT-1** Sheets (Export, Copy settings, Save preset, Settings) are 420 pt wide (Settings
  560), `panel` radius, system sheet presentation (`.sheet`), glass from the system; no custom
  background. (S)
- **CMP-SHT-2** Title (`title`) top-leading; actions bottom-trailing: Cancel (⎋, `.bordered`),
  then the primary (⏎, `.glassProminent`), 8 pt apart. Destructive primaries are `.red`
  bordered, never prominent. (S/T)
- **CMP-SHT-3** Form rows: label leading, control trailing, 12 pt row gap, grouped with
  `Form` `.formStyle(.grouped)`. (S)
- **CMP-SHT-4** The primary is disabled, never hidden, until the form is valid; the reason is in
  a `caption` `textSecondary` line above the buttons. (T)
- **CMP-SHT-5** The first field has focus on open. ⎋ always dismisses without side effects. (T)

### 4.7 Preset row and thumbnails

- **CMP-PR-1** Presets are grouped by pack under sticky headers (`sectionHeader`), searchable via
  a search field (`.searchable` style, 28 pt tall, ⌘F focuses it). Rows 32 pt tall, `control`
  radius on hover/selection. (S/T)
- **CMP-PR-2** Hovering a row previews it on the photo at once, with no dwell and no fade (the
  render budget is 100 ms); leaving the list, or scrolling, reverts. The preview applies only to
  the render, never to history. (T)
- **CMP-PR-3** Click applies, as one history step `Preset: <name>`; the row shows an `accent`
  check. Applying a preset is undoable. (T)
- **CMP-PR-4** The Amount slider (0–150%, default 100) appears at the top of the panel only
  after a preset is applied, as a standard slider row (§4.1); reset returns to 100. (S/T)
- **CMP-PR-5** The thumbnail-strip toggle swaps the list for a 2-column grid of `thumb`-radius
  thumbnails (rendered from the current photo, longest edge 160 px) with the name beneath at
  `caption`; thumbnails render on demand, visible first, with the same hover/click behaviour. (S/T)

### 4.8 History and Snapshots

- **CMP-HI-1** History lists steps newest first, each row 28 pt: label, time `caption`
  `textSecondary` trailing. The current step has `accent` text and a filled dot; steps after the
  current (redo-able) are `textTertiary`. (S)
- **CMP-HI-2** Click any step to go to it (render updates in ≤150 ms); this is not a new step.
  Editing then drops the later steps. ⌘Z / ⇧⌘Z move one step. (T)
- **CMP-HI-3** The first row is always `Original` (or `Imported from Lightroom`). (S)
- **CMP-HI-4** Snapshots: a `+` button in the panel header (⌘N) opens an inline name field; rows
  show name and date. Click applies the snapshot as a new history step `Snapshot: <name>`.
  Context menu / ⌫: Rename, Delete (confirm only on delete, via `destructive`). (T)

### 4.9 Crop

- **CMP-CR-1** Crop (R) overlays a frame: 1 pt white outline, 8 handles (4 corners as 16 pt
  L-shaped marks 3 pt thick, 4 edges as 3 × 24 pt bars), rule-of-thirds grid at `Color.white.opacity(0.4)`
  1 pt lines while dragging, dim outside the frame to 60% black. (S)
- **CMP-CR-2** Handles have a 24 pt hit target; the cursor changes to the matching resize cursor
  on hover; dragging inside the frame moves the photo under the frame. (T)
- **CMP-CR-3** Aspect picker in a small Control capsule above the frame: Free, Original, 1:1, 4:5,
  3:2, 16:9, plus the lock (L). ⇧ while dragging a corner toggles lock. (T)
- **CMP-CR-4** Straighten: dragging outside the frame rotates, angle shown as a `value` pill
  (`+1.4°`) while dragging, grid becomes 8 × 8 lines. Slider row for angle ±45°, step 0.1°. (S/T)
- **CMP-CR-5** `X` swaps orientation; ⌘[ / ⌘] rotate 90° ccw/cw; flip horizontal and vertical
  in the toolbar's Crop popover. ⏎ commits, ⎋ cancels, R toggles. (T)
- **CMP-CR-6** Committing is one history step `Crop`; the cropped result fills the window with
  the §3 layout rules. (T)

### 4.10 Histogram and clipping

- **CMP-HG-1** Histogram floats at the top of the right panel when on (toolbar button):
  height 80 pt, plot only, no axes; R, G, B at 60% opacity with screen-like additive blend,
  luminance outline in white. (S)
- **CMP-HG-2** J shows the clipping overlay (`clipShadow`, `clipHighlight`) on the photo and
  triangles at the histogram's corners lit in the same colors when clipped, `textTertiary`
  when not. Holding ⌥ while dragging an Exposure/Whites/Blacks/Highlights/Shadows slider shows
  the overlay for that drag only. (T)
- **CMP-HG-3** Histogram updates within one frame of a slider change at the display's refresh
  rate; it never stalls a drag. (T, speed budget)

### 4.11 Before / after

- **CMP-BA-1** `\` shows the original while held and returns on release; a quick tap
  (< 250 ms) toggles it and shows a `caption` pill `Before` / `After` at top centre of the photo
  for 1 s. The toolbar button toggles split mode. (T)
- **CMP-BA-2** Split mode: draggable vertical line (2 pt white, Clear glass 24 pt handle, resize
  cursor), Before on the left, labelled `Before` / `After` pills at the line's top. (S/T)

## 5. States

| State | Rule |
|---|---|
| Hover | `hoverFill` background on rows and cells, on at once and fading out over `Motion.hoverOut`; glass controls use `.interactive()`. The cursor stays the arrow, as in every Mac app (no pointing hand); resize cursors only on crop handles and the split line. Hover never changes layout. |
| Pressed | `pressedFill`; glass controls use the system press shimmer. |
| Selected | `accent` ring or `accent` text as specified per component; never a filled accent row. |
| Focused | System focus ring (`accent`) for keyboard focus only, 2 pt. |
| Disabled | `textTertiary`, no hover, no tooltip action; the control stays in place. |
| Inactive window | Panels and toolbar dim with the system's inactive-window look (`appearsActive`); the photo never dims. |
| Loading | A non-blocking 16 pt `ProgressView` (`.controlSize(.small)`) inside the control; never a full-window spinner. The photo shows the embedded preview first. |
| Error | A single inline `caption` line in `.red` under the control that failed; sheets keep their content and stay open. |
| Empty | `textSecondary` centred text with one action button, e.g. `No raw photos here` + `Choose Folder…`. |

- **ST-1** Hover, pressed, selected, focused and disabled are visually distinct from each other
  in a screenshot of each. (S)
- **ST-2** Every interactive element shows its hover state within 1 frame. (T)

## 6. Behavior not in PLAN.md

- **BEH-1** Hover preset preview: no dwell, ≤100 ms to render, revert ≤100 ms on leaving the
  list (speed budget). Moving between rows swaps the preview without reverting to the original
  in between; a newer hover cancels an unfinished render. (T)
- **BEH-2** Double-click resets: slider track, thumb or label (CMP-SL-6); section header does
  nothing on double-click beyond two toggles of collapse; double-click a curve point deletes
  it; double-click the crop frame commits; double-click the photo toggles fit ↔ 100%. (T)
- **BEH-3** Zoom: Space+drag or trackpad pinch zooms, ⌘0 fit, ⌘1 100%, ⌘+ / ⌘− step by ×1.5.
  Pan with drag when zoomed. (T)
- **BEH-4** Copy/paste: ⌘⇧C opens the group sheet (all groups checked except Crop and
  Calibration; Crop and Calibration shown unchecked); ⌘⇧V pastes the last chosen groups to the
  current photo, or the whole selection, as one step `Paste settings`. (T)
- **BEH-5** Applying to a selection: preset click with several photos selected applies to all of
  them, with a confirmation sheet only for > 20 photos. Undo is per photo. (T)
- **BEH-6** Saved on leaving a photo and on quit; no Save command or dirty indicator. (T)
- **BEH-7** Sidecar from a newer format opens read-only: a `caption` banner at the top of the
  right panel `Edited in a newer EmptyRoom. Read-only.`, with all controls disabled. (S)
- **BEH-8** Quit with exports running asks once; otherwise never prompts. (T)
- **BEH-9** Import window: thumbnails in a grid like §4.5 (cells 112 pt), all unchecked by default;
  already-imported photos shown dimmed with `Imported` caption and unselectable; `Import N`
  primary (§4.6). (S/T)

### 6.1 Keyboard shortcuts

Lightroom's where one exists. A shortcut here is a contract; changing one is a Human PR.

| Action | Key | Source |
|---|---|---|
| Hide / show all panels | Tab | PLAN (Lightroom uses ⇧Tab for all, Tab for side panels; EmptyRoom has one set) |
| Before / after | `\` hold or tap | Lightroom |
| Crop | R | Lightroom |
| Clipping | J | Lightroom |
| Undo / redo | ⌘Z / ⇧⌘Z | Lightroom, system |
| Copy / paste settings | ⌘⇧C / ⌘⇧V | Lightroom |
| Next / previous photo | → / ← | Lightroom |
| Export | ⌘E | Lightroom (⇧⌘E; here ⌘E) |
| Select all / toggle select | ⌘A / ⌘-click | system |
| Reset slider | double-click, ⌫ when focused | Lightroom |
| Reset section | ⌥-click its reset | Lightroom (⌥-click on header) |
| Zoom fit / 100% | ⌘0 / ⌘1 | system |
| New snapshot | ⌘N | Lightroom (⌘N) |
| Search presets | ⌘F | system |
| Back to folder | ⌘[ | system |
| Settings | ⌘, | system |

- **KEY-1** Every shortcut in the table works from a fresh launch with focus anywhere in the
  window except while a text field is editing; each is in the menu bar with its key. (T)
- **KEY-2** No shortcut is bound without a menu item. (code)

## 7. Motion

Motion is decided by how often it happens. Frequent actions are instant; motion is for moments
that show where something came from or went. Every animation is a `Motion` token; springs have
no bounce, exits are shorter than entries, and all of it is interruptible (a second Tab
mid-animation reverses from where it is).

| Token | What | Animation |
|---|---|---|
| — | Photo change (← →, filmstrip click), `\` before/after, preset hover preview, history step click, slider drag, histogram | **None.** Swap on the next frame. |
| `hoverOut` | Row and cell hover fill | On at once; off over 0.1 s `.easeOut` |
| `panelIn` / `panelOut` | Tab shows / hides panels, toolbar and filmstrip | Opacity plus a 12 pt slide toward their own edge (8 pt for toolbar and filmstrip). In: `.spring(duration: 0.22, bounce: 0)`. Out: 0.16 s `.easeOut` |
| `section` | Section expand / collapse; chevron rotation | `.spring(duration: 0.2, bounce: 0)`, height and opacity together |
| `tabKnob` | Segmented control knob | `.spring(duration: 0.22, bounce: 0)` |
| `morph` | Glass morphs (`glassEffectID`): toolbar → crop aspect capsule, pill appear | `.spring(duration: 0.3, bounce: 0)` |
| `zoom` | Fit ↔ 100% by double-click, anchored at the pointer | `.spring(duration: 0.25, bounce: 0)`; ⌘0 / ⌘1 are instant |
| `crop` | Entering / leaving crop: dim and frame fade, photo stays | In 0.2 s, out 0.15 s, `.easeOut` |
| `pill` | `Before` / `After` pill | In 0.12 s at scale 0.96 → 1; out 0.2 s after 1 s |
| (system) | Sheets, menus, popovers, tooltips, glass press | System defaults; never overridden |

- **MOT-1** Nothing animates longer than 0.3 s. (T, screen recording)
- **MOT-2** Everything in the "None" row is instant: no fade, crossfade or spring, by any
  input (keyboard or pointer). (T)
- **MOT-3** Every animation comes from a `Motion` token; no `withAnimation` or `.animation`
  with an inline curve, and no bounce. (code)
- **MOT-4** Nothing scales up from zero or from below 0.95. (S/T)
- **MOT-5** Reduce Motion on: every token with movement becomes a 0.15 s opacity fade; `morph`
  and `zoom` become instant; the instant row stays instant. (T)

## 8. Accessibility

- **A11Y-1** Reduce Transparency on: Panel/Control glass renders as opaque `Color(white: 0.14)`
  with a `separator` 1 pt border, same shape and layout; Clear level becomes the same opaque
  fill at 85% opacity. Read via `@Environment(\.accessibilityReduceTransparency)`. (T)
- **A11Y-2** Increase Contrast on: `track` rises to white 35%, `separator` to white 30%, the
  slider thumb gets a 1 pt black outline, `textSecondary` becomes `.primary`, focus ring 3 pt.
  Read via `\.colorSchemeContrast`. (T)
- **A11Y-3** Reduce Motion on: see MOT-5; auto-play and looping animation: none exist. (T)
- **A11Y-4** Every control has an accessibility label; icon-only buttons name their action,
  not the symbol. Xcode's accessibility audit passes on every screen. (T, UI test)
- **A11Y-5** The app is fully operable by keyboard: Tab order is toolbar → left panel → photo →
  right panel → filmstrip, and ⌃F7-style full keyboard access reaches every control. Because
  plain Tab hides panels (LAY-6), keyboard traversal between regions uses ⌥Tab / ⌥⇧Tab. (T)
- **A11Y-6** VoiceOver reads a slider as `<name>, <value>`, adjustable with ↑↓, and announces
  `Reset` as a button. The photo is an image labelled with its file name. (T)
- **A11Y-7** Information is never color alone: clipping overlays also show corner triangles lit,
  selection also uses ring (not just tint), edited badge uses an icon. (S)

## 9. Review checklist

A UI PR passes when, from its screenshots and the Try it steps:

1. Every number and color traces to §2 (TOK-*).
2. Layout matches §3 at 1100 × 700 and at 1800 × 1100.
3. Each touched component matches its §4 rules by id.
4. Hover, pressed, selected, focus and disabled screenshots exist where the PR adds or changes
   a control (§5).
5. Motion matches §7 (a token, the right row), and Reduce Motion is shown if motion changed.
6. Reduce Transparency and Increase Contrast screenshots are shown if a glass surface or
   a color changed (§8).
7. Shortcuts match §6.1.
8. The change is built from §1.1 components and tokens (BLD-1, BLD-2).

A review quotes the first failed id, e.g. `CMP-SL-2: the track is 6 pt, not 4 pt.`
