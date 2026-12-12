---
name: image-to-sf-symbol
description: "Make custom Apple SF Symbols from images, icons, logos, sketches or photos. Trace PNG, JPEG, HEIC, WebP and simple SVG into a monochrome Xcode .symbolset and verify rendering on macOS. 画像や写真からカスタムSFシンボルを作成する。"
license: MIT
---

# Image to SF Symbol

Use macOS 13+ and Swift. Resolve `scripts/` relative to this SKILL.md. Keep source and output paths relative to the user's project or use absolute paths. Work locally. The generator has no package dependencies.

## Choose the drawing

Inspect the source and the intended use. Preserve the identifying outline, internal holes and intentional asymmetry. Use a short asset name such as `custom.beacon` that fits the project.

- For a flat icon or silhouette, trace the supplied file directly. SVG input also goes through a mask, so strokes and overlapping shapes can become one outline.
- For a photo, sketch or busy illustration, identify the subject and the one or two details that distinguish it at 17 pt. If the silhouette alone works, use a cropped high-contrast or transparent input. Otherwise draw a simplified, self-contained SVG in the workspace using paths and basic shapes. Use a tight viewBox, consistent stroke widths, rounded joins where appropriate, and transparent gaps. Remove texture, shadows, lighting and perspective detail that disappear at small sizes. Keep the source intact. Tell the user about the redraw.
- For exact logo reproduction, preserve proportions and letterforms. If separation or simplification changes the mark, explain the limitation and request a clean source when needed. Never present a guessed reconstruction as an exact trace.

## Generate and inspect

Use a fresh output directory for each attempt. Replace the example paths and name.

```sh
swift "$SKILL_DIR/scripts/symbol.swift" input.png custom.beacon output --weights three
swift "$SKILL_DIR/scripts/check.swift" output
```

Set `SKILL_DIR` to the directory containing this file. The first command creates `preview.png` plus `Assets.xcassets/custom.beacon.symbolset/`. The second requires full Xcode, compiles the catalog with actool, then loads the asset in AppKit and writes `proof.png`. If full Xcode is unavailable, report what was verified and show the trace preview.

Compare source, preview and proof visually. Check orientation, holes, isolated specks, baseline, apparent weight and readability at 13 and 17 pt on both backgrounds. Proof columns are 13, 17, 24, 32 and 40 pt. The overlap score compares the path against the selected binary mask. It cannot assess whether that mask depicts the intended subject.

- Mixed background or opaque rectangle: choose `--ink dark` for dark marks, `light` for white marks or `alpha` for transparent silhouettes. Default `auto` uses transparency or edge brightness. If a transparent image contains opaque white cutouts, try `dark`.
- If HEIC decoding yields a blank image in a restricted environment, retry with a PNG or JPEG export.
- Broken lines or clogged holes: lower or raise `--threshold` (1–254) respectively. Higher values retain less ink.
- Specks or lost details: adjust `--min-area` (default 24 square pixels) or `--tolerance` (default 1.35 pixels). Lower values retain more detail. The long edge is sampled at 768 px.
- If an offset merges shapes or erases fine detail, widen the gaps in a redraw or use `--weights regular` (the CLI default). Three weights are independent static Light, Regular and Bold drawings. All use S/M/L scales. There is no variable interpolation, layer animation or multicolor output.

## Deliver

Give the path to the generated .symbolset and proof, supported weights, any design changes and unresolved limitations. If asked to integrate, copy only the named .symbolset into the target .xcassets after checking for name conflicts. Keep the surrounding catalog intact. Use `Image("custom.beacon")` in SwiftUI or `UIImage(named: "custom.beacon")` in UIKit. For an iOS project, run its normal build when available. The standalone proof verifies macOS rendering.
