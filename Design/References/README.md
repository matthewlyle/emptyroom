# Reference board

Linked, not copied: no paid assets or third-party screenshots are stored here. Each entry says
what to look at and which `DESIGN.md` rule it informs. EmptyRoom's own screenshots go in this
folder once the app exists (`Tools/mac-probe.sh` output), named `NN-what.png`.

| # | Reference | What to look at | Informs |
|---|---|---|---|
| 1 | [Meet Liquid Glass (WWDC25 219)](https://developer.apple.com/videos/play/wwdc2025/219) | Lensing at panel edges; regular vs clear; glass sits above content, never in it | TOK-G1–G4, §2.5 |
| 2 | [Build a SwiftUI app with the new design (WWDC25 323)](https://developer.apple.com/videos/play/wwdc2025/323) | `GlassEffectContainer`, `glassEffectID` morphs, toolbar grouping, scroll-edge fade | TOK-G1, CMP-PN-1, CMP-TB-4 |
| 3 | [Get to know the new design system (WWDC25 356)](https://developer.apple.com/videos/play/wwdc2025/356) | Concentric corners, hierarchy, restrained tint | TOK-R1, TOK-C2 |
| 4 | [HIG: Materials](https://developer.apple.com/design/human-interface-guidelines/materials) | Glass for the controls layer only; sliders and toggles in the content layer | TOK-G2, TOK-G3 |
| 5 | [HIG: Sliders](https://developer.apple.com/design/human-interface-guidelines/sliders) | Value display and min/max communication | CMP-SL-1, CMP-SL-10 |
| 6 | [Photomator interface overview](https://support.pixelmator.com/photomator-user-guide/get-started/interface-overview) | Photo centred, tools beside it, one dense adjustment column | LAY-1, LAY-5 |
| 7 | [Photomator tools and features](https://support.pixelmator.com/photomator-user-guide/get-started/photomator-tools-and-features) | Tool grouping and order in the adjustment list | CMP-SH-5 |
| 8 | [Lightroom Classic Develop module](https://helpx.adobe.com/lightroom-classic/desktop/process-and-develop-photos/develop-module-tools.html) | Left: Presets, Snapshots, History; right: ordered panels with on/off switches and resets | CMP-SH-1, CMP-HI-*, §6 |
| 9 | [Lightroom Classic: Basic adjustments](https://helpx.adobe.com/lightroom-classic/desktop/help/applying-adjustments-develop-module-basic.html) | Slider scales, signed values, double-click reset | CMP-SL-6, CMP-SL-10 |
| 10 | [Lightroom Classic shortcuts](https://helpx.adobe.com/lightroom-classic/desktop/introduction-to-lightroom-classic/keyboard-shortcuts.html) | Tab / ⇧Tab panel hiding, `\`, R, J | §6.1, LAY-6 |
| 11 | [Capture One features](https://www.captureone.com/en/features) | Tool tabs, typed values beside sliders, crop tool with aspect presets | CMP-SL-5, CMP-CR-3 |
| 12 | [Adopting Liquid Glass](https://developer.apple.com/documentation/TechnologyOverviews/adopting-liquid-glass) | Reduce Transparency / Motion behaviour of the system glass | §8, MOT-4 |

## How to add screenshots

After the first UI milestone, replace entries 6, 8 and 11 with the app's own side-by-side: the
same photo in EmptyRoom, taken with `Tools/mac-probe.sh`, annotated with the rule ids it
satisfies. Competitor screenshots taken for this are stored only under `/tmp`, never committed.
