# EmptyRoom: plan

A small, native Mac raw editor for two people (Matt and his girlfriend), replacing Lightroom for
editing. Sony raws only, non-destructive, full step history, Lightroom presets and LUTs. No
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
| History | Saved with the photo and kept across launches, like Lightroom. Undo/redo, click any step to go back to it, and named snapshots. |
| Lightroom edits | When a raw has a Lightroom `.xmp` next to it (from "Original + Settings" export) and no sidecar, its settings become the first history step, "Imported from Lightroom". |
| Distribution | Developer ID signed and notarized (team `LQ2SFRWR75`), with Sparkle updates. |
| Name | EmptyRoom |

## Tools (v1)

- **Light:** white balance (temperature, tint, as shot), exposure, contrast, highlights, shadows,
  whites, blacks.
- **Presence:** clarity, texture, dehaze, vibrance, saturation.
- **Tone curve:** RGB and per-channel point curves, plus Lightroom's parametric curve so presets
  that use it render correctly.
- **Color mixer:** hue, saturation and luminance for 8 color bands. Also black & white with a gray
  mixer, because presets need it.
- **Color grading:** shadows, midtones, highlights, blending and balance. Lightroom's older split
  toning maps onto this.
- **Calibration:** red/green/blue primaries and shadow tint. There's no panel for it; it exists
  because presets set it.
- **Detail:** sharpening (amount, radius, detail, masking), luminance and color noise reduction.
- **Effects:** grain (amount, size, roughness), post-crop vignette (amount, midpoint, feather,
  roundness).
- **Crop:** free or fixed aspect ratio, straighten, rotate 90°, flip.
- **Presets:** VSCO Film (the "Standard" versions plus the Toolkits) and SMAL (Lightroom versions)
  come bundled. You can import any `.lrtemplate` or `.xmp` preset, save your own from the current
  settings, and set an Amount (0–150%).
- **LUTs:** `.cube` files, with an opacity slider.
- **Lens corrections:** Sony's lens correction is on by default in the raw engine. There are no
  controls for it.

Not in v1: masks, healing, lens-correction controls, HDR output, side-by-side compare,
keywords or ratings.

## Interface

Dark Liquid Glass, following the macOS 27 HIG. The photo fills the window edge to edge, and the
tools float over it in glass panels.

- **Toolbar** (glass, top centre): back to folder, before/after, crop, histogram, export.
- **Adjustments** (glass, right): collapsible sections in the order above. Sliders show their
  value, which you can click to type. Double-click a slider to reset it, and use the arrow keys to
  nudge it. Each section has a reset and an on/off switch.
- **Presets and history** (glass, left; tabs Presets / History / Snapshots): presets are grouped by
  pack and searchable. Hovering over one previews it on the photo; clicking applies it. A toggle
  shows a strip of small thumbnails of the current photo rendered with each preset in the pack.
- **Filmstrip** (glass, bottom): the photos in the current folder. Click or use the arrow keys to
  move between photos. ⌘- or shift-click to select several for copy/paste, applying a preset, or
  export.
- **Tab** hides all panels. Panels move and fade with the standard system animations, and become
  plain crossfades when Reduce Motion is on.
- **While editing:** a live histogram with clipping warnings (shown on the photo while you hold
  ⌥ and drag, or toggled with J). Before/after with `\` (hold) or a draggable split line.
- **Lightroom shortcuts:** `\` before/after, R crop, ⌘⇧C / ⌘⇧V copy and paste settings (a sheet
  to choose which groups), ⌘Z / ⌘⇧Z undo and redo, arrow keys to move between photos, Tab to
  hide panels, J clipping, ⌘E export. No pick/reject flags or ratings.

### Windows besides the editor

- **Import:** detects an SD card or camera, shows thumbnails, and copies the selected photos into
  the Inbox under `YYYY-MM-DD/`. Each copy is checked against the original, and photos already
  imported are skipped.
- **Export sheet:** folder (defaults to the server's `photos/Albums/`, then remembers your last
  choice), album subfolder, JPEG quality, long edge (original / 4096 / 2048 / custom), sRGB. EXIF
  capture date and GPS are kept so Plex sorts the photos correctly.
- **Settings:** server Library and Albums paths, Inbox path, preset and LUT folders.

## Architecture

```
EmptyRoom.xcodeproj           app target (SwiftUI, macOS 27), synchronized groups
EmptyRoomKit/                 local Swift package, no AppKit/SwiftUI: shareable with iPad later
  Settings/                  DevelopSettings (Lightroom parameter names), merge, diff, Codable
  Presets/                   .lrtemplate (Lua table) and .xmp (crs:) parsers -> DevelopSettings
  Sidecar/                   .emptyroom file: settings, history, snapshots; versioned format
  Render/                    Core Image pipeline + Metal CI kernels
  Ingest/                    card import, send-to-server, Lightroom .xmp import
```

### Settings model

`DevelopSettings` uses Lightroom's own parameter names and ranges (`Exposure2012`,
`Contrast2012`, `HueAdjustmentRed`, `ToneCurvePV2012`, `SplitToningShadowHue`,
`PostCropVignetteAmount`, …). A preset is a partial `DevelopSettings`. Applying one overwrites
only the keys it sets, exactly as in Lightroom, so preset files, Lightroom `.xmp` sidecars and our
own sidecars all use one vocabulary and need no translation tables. EmptyRoom-only keys (the LUT
file and its opacity, the preset amount) live in a separate namespace.

### Sidecar (`*.emptyroom`, JSON)

```json
{
  "format": 1,
  "current": { "Exposure2012": 0.35, "Contrast2012": 15, "...": "..." },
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
  editing after that (or after an undo) drops the steps after it (Lightroom behaviour).
  Applying a snapshot is itself a step.
- Writes are atomic (temp file + rename), at most one per half second while dragging, and
  flushed when you leave a photo or quit. A photo with no edits gets no sidecar.
- A newer `format` is opened read-only, with a notice, rather than overwritten. A file that
  doesn't decode (or whose `cursor` is outside `history`) opens the photo unedited, with a
  notice, and is left as it is: nothing is saved for that photo.

### Render pipeline

```
ARW ─ CIRAWFilter ─────────── exposure, white balance, noise reduction, lens correction
      (scaleFactor = view size while editing, 1.0 on export)
   ─ crop / straighten
   ─ clarity / texture / dehaze ─ local contrast at three radii, scaled to image size
   ─ tone kernel ─────────────── contrast, highlights, shadows, whites, blacks,
                                 parametric curve + point curves (baked into a 1D curve texture)
   ─ color kernel ────────────── calibration, color mixer, vibrance / saturation,
                                 color grading, black & white mix
   ─ LUT (CIColorCubeWithColorSpace, sRGB)
   ─ sharpening ─ vignette ─ grain (sized relative to the image, so preview matches export)
   ─ display (Metal view, P3) / export (sRGB JPEG + source metadata)
```

- The tone and color stages are Metal `CIColorKernel`s, so sliders stay live without rebuilding
  a LUT on the CPU.
- Lightroom's maths isn't public. Each slider is a close match fitted by eye, not a copy. The
  acceptance test is side-by-side renders against Matt's own Lightroom exports in
  `~/Photos/export` and against the same photos run through his presets in Lightroom.
- Previews render at screen size. Full resolution is used only for 1:1 zoom and export.
  Thumbnails come from the JPEG embedded in each ARW; once a photo is edited, a rendered thumbnail
  is cached in `~/Library/Caches/EmptyRoom`.

## Milestones

1. **Open and edit:** project skeleton, open a folder, filmstrip, raw render, Light and Presence
   sliders, sidecar, history and undo, Liquid Glass layout.
2. **Full tool set:** tone curve, color mixer, color grading, calibration, detail, effects, crop.
3. **Presets and LUTs:** both preset parsers, bundled packs, hover preview, thumbnail strip,
   amount, save and import; `.cube` LUTs.
4. **Workflow:** histogram, clipping, before/after, copy/paste with group choice, preset applied
   to a selection, batch export.
5. **Ingest:** Import window, Inbox, Send to Server, Lightroom `.xmp` import.
6. **Ship:** Developer ID signing, notarization, Sparkle updates; install on her Mac.

Each milestone ends with something usable on real a7 II files.

## Presets shipped

Only Matt's VSCO Film and SMAL packs are bundled. His girlfriend has no presets of her own; she
uses the bundled ones and anything saved in the app.
