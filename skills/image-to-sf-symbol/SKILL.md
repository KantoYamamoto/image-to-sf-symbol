---
name: image-to-sf-symbol
description: "Make custom Apple SF Symbols from images, icons, logos, sketches or photos. Trace PNG, JPEG, HEIC, WebP and simple SVG into an Xcode .symbolset with static or interpolated weights, optional palette layers and AppKit rendering checks. 画像や写真からカスタムSFシンボルを作成する。"
license: MIT
---

# Image to SF Symbol

Use macOS 13+ and Swift. Resolve `scripts/` relative to this SKILL.md. Keep source and output paths relative to the user's project or use absolute paths. Work locally. The generator has no package dependencies.

## Choose the drawing

Start with the intended action or content. Compare the design with a similar system symbol at the target text style. Check simplicity, visual weight, perspective, negative space and recognition at the smallest size. Use SF Symbols components for standard badges and enclosures when practical. Respect the app’s Info restrictions. Avoid replicating Apple hardware or editing protected system glyphs. See [Apple workflow](references/apple.md) for catalog search, template comparison, layers and Draw.

Inspect the source and the intended use. Preserve the identifying outline, internal holes and intentional asymmetry. Use a short asset name such as `custom.beacon` that fits the project.

- For a flat icon or silhouette, trace the supplied file directly. SVG input also goes through a mask, so strokes and overlapping shapes can become one outline.
- For pixel art, set `--pixel-grid` to the number of cells along the longer edge (8–128). Use Regular to keep exact square cells and omit `--tolerance`. Try a smaller grid for a chunkier look, checking the original against the result for lost holes and asymmetry. Inspect at display size because the system can antialias the edges.
- For a photo, sketch or busy illustration, identify the subject and the one or two details that distinguish it at 17 pt. If the silhouette alone works, use a cropped high-contrast or transparent input. Otherwise draw a simplified, self-contained SVG in the workspace using paths and basic shapes. Use a tight viewBox, consistent stroke widths, rounded joins where appropriate, and transparent gaps. Remove texture, shadows, lighting and perspective detail that disappear at small sizes. Keep the source intact. Tell the user about the redraw.
- For exact logo reproduction, preserve proportions and letterforms. If separation or simplification changes the mark, explain the limitation and request a clean source when needed. Never present a guessed reconstruction as an exact trace.

## Generate and inspect

Choose the weight and layer options for this use.

- For UI that follows font weight, use `--weights variable`. It generates three matching Small sources for system interpolation across nine weights and three scales. This differs from variable color or variable draw.
- For a fixed mark use `--weights regular` (default). For independent static Light, Regular and Bold drawings use `--weights three`.
- If an icon has a distinct body and separate accents outside it, `--layers accents` with regular or variable weights gives two hierarchical/palette layers. Inspect the assignment. For overlapping shapes, custom layer order, intrinsic colors or Draw, follow [Apple workflow](references/apple.md).
- Default template v4 supports older tools. Use `--template 7` for a current template when the consuming project uses Xcode 26 or later.

Use a fresh output directory for each attempt. Replace the example paths and name.

```sh
swift "$SKILL_DIR/scripts/symbol.swift" input.png custom.beacon output --weights variable
swift "$SKILL_DIR/scripts/check.swift" output
```

Set `SKILL_DIR` to the directory containing this file. The first command creates `preview.png` plus `Assets.xcassets/custom.beacon.symbolset/`. The second requires full Xcode, compiles the catalog with actool, then loads the asset in AppKit and writes `proof.png` and `alignment.png`. If full Xcode is unavailable, report what was verified and show the trace preview.

If the generator writes `ink-options.png`, inspect it before accepting the trace. The first mask is the exported selection. A dark or light mask can recover opaque details lost in the alpha silhouette. If another mask better matches the subject, rerun with its `--ink` flag in a new directory and check that output. Keep any explicit user choice.

Compare source, preview and both charts visually. In `alignment.png` compare S/M/L against adjacent letters at 24 pt. Adjust optical spacing with `--left-margin` and `--right-margin` (default 8 each at Medium scale, negative values allowed). Check orientation, holes, isolated specks, baseline, apparent weight and readability at 13 and 17 pt on both backgrounds. Proof columns are 13, 17, 24, 32 and 40 pt. The overlap score compares the path against the selected binary mask. It cannot assess whether that mask depicts the intended subject.

Read any `Review` lines from the checker. At 2×, these flag a 13 or 17 pt rendering with no pixel at 50% opacity or with fewer separate shapes or holes than the same weight at 64 pt. Inspect those weights in the first two proof columns. Widen gaps or strengthen thin strokes when needed. Report any remaining legibility issues.

- Mixed background or opaque rectangle: choose `--ink dark` for dark marks, `light` for white marks or `alpha` for transparent silhouettes. Default `auto` uses transparency or edge brightness. If a transparent image contains opaque white cutouts, try `dark`.
- If HEIC decoding yields a blank image in a restricted environment, retry with a PNG or JPEG export.
- Broken lines or clogged holes: lower or raise `--threshold` (1–254) respectively. Higher values retain less ink.
- Specks or lost details: adjust `--min-area` (default 24 square pixels) or `--tolerance` (default 1.35 pixels). Lower values retain more detail. The default long edge is 768 px. Pixel grids use whole cells within that limit.
- If an offset merges shapes or erases fine detail, widen the gaps in a redraw or use a static mode. If interpolation was requested, explain any fallback. Verify that the lightest strokes remain visible and the heaviest openings stay clear.

## Deliver

Give the paths to the generated .symbolset and charts, supported weights and layers, any design changes and unresolved limitations. If asked to integrate, copy only the named .symbolset into the target .xcassets after checking for name conflicts. Keep the surrounding catalog intact. Use `Image("custom.beacon")` in SwiftUI or `UIImage(named: "custom.beacon")` in UIKit. For an actionable image, supply a localized label describing its purpose. Use a labeled control or hide purely decorative images from accessibility to avoid duplicate speech. Match surrounding Dynamic Type styles. Check direction-sensitive icons in right-to-left layouts. For an iOS project, run its normal build when available. The standalone proof verifies macOS rendering.
