# EmptyRoom: plan

A small, native Mac raw editor for two people (Matt and his girlfriend), a raw editor.
Sony raws only, non-destructive, full step history and LUTs. No
catalog, keywords, ratings or search: folders on disk are the organization (see
`~/homelab/photos.md`).

## Decisions

| Area | Decision |
|---|---|
| Platform | macOS 27 only, SwiftUI, dark only. iPad/iPhone later, so the editing core is a separate package with no AppKit. |
| Users | Each person on their own Mac with their own photos. No sync or shared editing. |
| Cameras | Sony a7 II (ILCE-7M2). It is in `CIRAWFilter.supportedCameraModels`. The RX100 III is no longer supported: its raws open through the same generic raw-engine render as any other camera, with no camera-specific profile. Apple's raw engine is used and no other raw library is needed. |
| Photo location | Hybrid. New shoots go to a local Inbox (`~/Pictures/EmptyRoom Inbox`). "Send to Server" moves a raw and its sidecar to `photos/Library/YYYY/YYYY-MM-DD/`. Older photos open straight from the server. |
| Edits | A JSON sidecar next to each raw (`DSC01234.ARW.emptyroom`) holding current settings, the full history and named snapshots. Originals are never written. |
| History | Saved with the photo and kept across launches. Undo/redo, click any step to go back to it, and named snapshots. |
| Distribution | Developer ID signed and notarized (team `LQ2SFRWR75`), with Sparkle updates. |
| Name | EmptyRoom |

## Tools (v1)

- **Light:** white balance (temperature, tint, as shot), exposure, contrast, highlights, shadows,
  whites, blacks.
- **Presence:** clarity, texture, dehaze, vibrance, saturation.
- **Tone curve:** RGB and per-channel point curves.
- **Color mixer:** hue, saturation and luminance for 8 color bands. Also black & white with a gray
  mixer.
- **Color grading:** shadows, midtones, highlights, global, blending and balance.
- **Detail:** the raw decoder's own sharpening, detail, noise reduction, color noise and moiré reduction. Defaults are the decoder's values for each photo.
- **Effects:** grain (amount, size, roughness), post-crop vignette (amount, midpoint, feather,
  roundness).
- **Crop:** free or fixed aspect ratio, straighten, rotate 90°, flip.
- **LUTs:** `.cube` files (any DOMAIN_MIN/MAX), an input space per LUT (sRGB / Rec.709 default, Display P3, S-Log3 / S-Gamut3.Cine, ACEScct; remembered per file), and an opacity slider.
- **Lens corrections:** Sony's lens correction is on by default in the raw engine. There are no
  controls for it.

Not in v1: masks, healing, lens-correction controls, HDR output, side-by-side compare,
keywords or ratings.

## Interface

Dark Liquid Glass, following the macOS 27 HIG. The photo fills the window edge to edge, and the
tools float over it in glass panels.

- **Toolbar** (glass, top centre): back to folder, before/after, crop, histogram, export.
- **Right rail** (glass): Light (with Tone Curve), Color, Effects, Detail and LUT icons. An icon
  opens its section in a flyout beside the rail; clicking it again, ⎋ or clicking the photo
  closes it. A dot on an icon says the section holds a changed value. Sliders show their value,
  which you can click to type. Drag anywhere on a row, swipe two fingers over it or drag the
  number to change it; hold ⇧ for fine steps. Double-click a row to reset it, and use the arrow
  keys to nudge it. Each section has a reset and an on/off switch. ⌘K jumps to a slider by name.
- **Left rail** (glass): Presets, History and Snapshots, each opening a flyout.
- **Filmstrip** (glass, bottom): the photos in the current folder. Click or use the arrow keys to
  move between photos. ⌘- or shift-click to select several for copy/paste or
  export.
- **Tab** hides the rails, flyouts, toolbar and filmstrip. They move and fade with the standard system animations, and become
  plain crossfades when Reduce Motion is on.
- **While editing:** a live histogram with clipping warnings (shown on the photo while you hold
  ⌥ and drag, or toggled with J). Before/after with `\` (hold) or a draggable split line.
- **Shortcuts:** `\` before/after, R crop, ⌘⇧C / ⌘⇧V copy and paste settings (a sheet
  to choose which groups), ⌘Z / ⌘⇧Z undo and redo, arrow keys to move between photos, Tab to
  hide panels, J clipping, ⌘E export, ⌘K jump to a slider. No pick/reject flags or ratings.

### Windows besides the editor

- **Import:** detects an SD card or camera, shows thumbnails, and copies the selected photos into
  the Inbox under `YYYY-MM-DD/`. Each copy is checked against the original, and photos already
  imported are skipped.
- **Export sheet:** folder (defaults to the server's `photos/Albums/`, then remembers your last
  choice), album subfolder, JPEG quality, long edge (original / 4096 / 2048 / custom), color space (sRGB or Display P3, remembered, profile embedded). EXIF
  capture date and GPS are kept so Plex sorts the photos correctly.
- **Settings:** server Library and Albums paths, Inbox path and LUT folder.

## Architecture

```
EmptyRoom.xcodeproj           app target (SwiftUI, macOS 27), synchronized groups
EmptyRoomKit/                 local Swift package, no AppKit/SwiftUI: shareable with iPad later
  Settings/                  DevelopSettings (EmptyRoom's own names), merge, diff, Codable
  Sidecar/                   .emptyroom file: settings, history, snapshots; versioned format
  Render/                    Core Image pipeline + Metal CI kernels
  Ingest/                    card import, send-to-server
```

### Settings model

`DevelopSettings` uses EmptyRoom's own camelCase keys (`exposure`, `contrast`, `hueRed`,
`toneCurve`, `gradeShadowHue`, `vignetteAmount`, `lut`, …). Settings are a partial dictionary:
missing keys mean "default", and copying settings overwrites only the keys it sets.

A format 1 sidecar (the earlier key names) is read through a key table into these names: every
setting with a native equivalent carries over in the current settings, each history step and each
snapshot. Calibration, the parametric curve, process-version and unknown keys are dropped, and the
photo shows a notice that older settings were dropped. The file stays as it is until the next edit
writes it as format 2.

### Sidecar (`*.emptyroom`, JSON)

```json
{
  "format": 2,
  "current": { "exposure": 0.35, "contrast": 15, "...": "..." },
  "history": [
    { "id": "…", "label": "Original", "date": "2026-01-01T10:00:00Z", "settings": {} },
    { "id": "…", "label": "Preset: S - Kodak Portra 400 +", "date": "…", "settings": { "...": "full state" } },
    { "id": "…", "label": "Exposure +0.35", "date": "…", "settings": { "...": "..." } }
  ],
  "cursor": 2,
  "snapshots": [ { "id": "…", "name": "Warm version", "date": "…", "settings": { "...": "..." } } ]
}
```

- `history[0]` is always "Original" (no settings), so the first edit can be undone. `cursor` is the
  index of the step being shown, and `current` equals `history[cursor].settings`. Dates are
  ISO 8601; ids are UUIDs.
- Each history step stores the full state rather than a diff. That keeps it simple and
  impossible to corrupt, and the files stay a few KB to a few hundred KB.
- One slider drag is one step, labelled like `Exposure +0.35`: changes to the same sliders less
  than a second apart update the step instead of adding one. Clicking a step shows its state;
  editing after that (or after an undo) drops the steps after it.
  Applying a snapshot is itself a step.
- Writes are atomic (temp file + rename), at most one per half second while dragging, and
  flushed when you leave a photo or quit. A photo with no edits gets no sidecar.
- A newer `format` is opened read-only, with a notice, rather than overwritten. A file that
  doesn't decode (or whose `cursor` is outside `history`) opens the photo unedited, with a
  notice, and is left as it is: nothing is saved for that photo.

### Render pipeline

```
ARW ─ CIRAWFilter ─────────── white balance, noise reduction, lens correction, full range
                                 (extendedDynamicRangeAmount 2: values above SDR white are kept)
      (scaleFactor = view size while editing, 1.0 on export)
   ─ crop / straighten
   ─ clarity / texture / dehaze ─ local contrast at three radii, scaled to image size
   ─ exposure ─────────────────── a multiply in scene-linear light (the decode stays cached)
   ─ tone kernel ─────────────── contrast, highlights, shadows, whites, blacks (table spans 0…64×),
                                 point curves (baked into a 1D curve texture)
   ─ color kernel ────────────── color mixer, vibrance / saturation,
                                 color grading, black & white mix
   ─ LUT (CIColorCube, in the input space chosen per LUT: sRGB, Display P3, S-Log3, ACEScct)
   ─ sharpening ─ vignette ─ grain (sized relative to the image, so preview matches export)
   ─ output transform ────────── the one step from scene-linear to a display or file space:
                                 display (Metal view, P3) / export (sRGB or P3 JPEG + source metadata);
                                 both gamut-map (CSS Color 4, OkLCh chroma) instead of clipping
```

- Every stage up to the output transform works on scene-linear light in the working space
  (linear Display P3, D65), with mid-gray 0.18 as the pivot of the tone tools. The tone and color
  kernels edit on one scene-referred log axis, `log2(1 + x / a)` (`erShape`, defined once, 5 stops
  over mid-gray is 1), and return linear; the color mixer's hue wheel uses its own local power axis.
  None of them encodes to a display space. Only the output transform does.
- Luminance weights come from `WorkingSpace.luminanceWeights`, derived from the working space's
  primaries and white point (Y = 0.2290 R + 0.6917 G + 0.0793 B); no stage hard-codes its own.

- The tone and color stages are Metal `CIColorKernel`s, so sliders stay live without rebuilding
  a LUT on the CPU.
- Each slider is defined by what it must do, not by matching another app. The acceptance test is
  the render-property tests (`RenderPropertyTests.swift`: Exposure +1 doubles linear values, neutral
  stays neutral, every tone tool is monotonic) and the ColorChecker measurement
  (`Tools/colorchecker.sh --check`) of an unedited render, whose ΔE2000 change is reported per
  render PR.
- Previews render at screen size. Full resolution is used only for 1:1 zoom and export.
  Thumbnails come from the JPEG embedded in each ARW; once a photo is edited, a rendered thumbnail
  is cached in `~/Library/Caches/EmptyRoom`.

## Milestones

1. **Open and edit:** project skeleton, open a folder, filmstrip, raw render, Light and Presence
   sliders, sidecar, history and undo, Liquid Glass layout.
2. **Full tool set:** tone curve, color mixer, color grading, calibration, detail, effects, crop.
3. **LUTs:** `.cube` LUTs.
4. **Workflow:** histogram, clipping, before/after, copy/paste with group choice, batch export.
5. **Ingest:** Import window, Inbox, Send to Server.
6. **Ship:** Developer ID signing, notarization, Sparkle updates; install on her Mac.
7. **Out of the old app:** presets, `.xmp` import and key names from the old app removed; settings use
   EmptyRoom's own names.
8. **Native raw pipeline:** decode and demosaic into linear light, with EmptyRoom's own tone and
   color stages.
9. **Color science and HDR:** measured color accuracy against a ColorChecker, and HDR display
   and export.

Each milestone ends with something usable on real a7 II files.
