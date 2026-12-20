# ColorChecker measurement

`Tools/colorchecker.sh` renders a studio-scene raw with no edits, picks white balance on the
chart's neutral 8 patch, reads the 24 patches at fixed coordinates, converts them to CIELAB D50
(display P3 → XYZ D65 → Bradford → D50) and prints each patch's and the mean ΔE2000, with ΔL*, ΔC*
and Δh (hue-angle difference in degrees), against X-Rite's post-2014 ColorChecker Classic values.

## Download (the raw is cached, never committed)

The chart is the ColorChecker Color Rendition Chart (the Classic's 24 patches) in Imaging Resource's
a7 II Multi Target shot. DPReview's studio scene blocks scripted downloads and needs a login, so the tool
uses Imaging Resource's old site instead:

```
mkdir -p ~/.cache/emptyroom-fixtures/colorchecker
curl -L -A Mozilla/5.0 -o ~/.cache/emptyroom-fixtures/colorchecker/ILCE-7M2.ARW \
  https://old.imaging-resource.com/PRODS/sony-a7-ii/FULLRES/A7M2hVFAI00100.ARW
```

Only the a7 II is measured: the RX100 III is no longer a supported camera, and Imaging Resource has no
RX100 III raw at the equivalent address. `EMPTYROOM_COLORCHECKER_DIR` points the tool at another folder.

## Use

- `Tools/colorchecker.sh` prints CSV: `camera,patch,name,L,a,b,deltaE2000,dL,dC,dh`, then a `mean` row per camera.
- `Tools/colorchecker.sh --check` prints each ΔE2000's change against `Tools/colorchecker-baseline.csv`.
- Patch positions per camera are in `Tools/colorchecker-charts.json`: centre of patch 1, the step along a row
  and down a column, the half-side of the averaged square, all in full-resolution pixels of the rendered image.
