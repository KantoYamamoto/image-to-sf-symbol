# Image to SF Symbol

Turn an icon, logo or sketch into a custom SF Symbol for SwiftUI and UIKit. One skill works with **Codex and Claude Code** on macOS. [日本語ガイド](README.ja.md)

![A lighthouse rendered by AppKit at five sizes in Light, Regular and Bold on two backgrounds](examples/proof.png)

The [source lighthouse](examples/beacon.svg) after Xcode compilation, rendered by AppKit at 13, 17, 24, 32 and 40 pt. The three weights change the outline while keeping the same layout width.

## Install

Run this in your project with Node.js and npm available. Omit either agent name to install for just one.

```sh
npx skills add KantoYamamoto/image-to-sf-symbol --skill image-to-sf-symbol -a codex claude-code
```

Alternatively, copy the whole [skill folder](skills/image-to-sf-symbol) into `.agents/skills/` for [Codex](https://developers.openai.com/codex/skills/) or `.claude/skills/` for [Claude Code](https://code.claude.com/docs/en/skills). Start a new session in the project.

Use macOS 13+ with Swift. The scripts use Apple frameworks and run locally without package downloads or image upload services. Your coding agent may still send inputs to its model provider. The compiled preview needs full Xcode selected as the developer directory.

## Try it

Attach a file or reference a path in your project.

**Codex**

```text
$image-to-sf-symbol Turn assets/beacon.png into custom.beacon.
Check all three weights and show me the 17 pt result before integrating.
```

**Claude Code**

```text
/image-to-sf-symbol Simplify this photo into a recognizable silhouette for a tab bar.
Keep the two windows visible. Generate a symbol set and show the proof.
```

Flat icons and transparent silhouettes work best. For a busy photo the agent first draws a simpler SVG using the recognizable features. This step depends on visual judgment. The Swift script itself traces contrast or transparency.

## Run the example without an agent

From a checkout of this repository, choose a new output directory.

```sh
scripts=skills/image-to-sf-symbol/scripts
swift "$scripts/symbol.swift" examples/beacon.svg custom.beacon output --weights variable --layers accents
swift "$scripts/check.swift" output
```

- Compare `output/preview.png` with the original. The overlap score measures fidelity to the selected mask, so inspect the subject and gaps yourself.
- Open `output/proof.png` to see the compiled result. The checker runs `xcrun actool`, loads the asset from a temporary bundle and renders it with AppKit.
- Check [alignment.png](examples/alignment.png) for the baseline, cap height and spacing at all three scales. The [two-color proof](examples/palette.png) shows all nine weights for this example.
- Copy **only** `output/Assets.xcassets/custom.beacon.symbolset` into your app's existing asset catalog. Check for an existing asset of that name first.

```swift
Image("custom.beacon")
    .font(.body.weight(.semibold))
    .symbolRenderingMode(.palette)
    .foregroundStyle(.primary, .orange)
    .accessibilityLabel("Lighthouse")
```

Use `UIImage(named: "custom.beacon")` in UIKit. This is an app asset. See [Apple’s guide to custom symbols](https://developer.apple.com/documentation/technologyoverviews/creating-custom-sf-symbols).

## Keep pixel art square

For this [15 × 13 heart](examples/pixel-heart.svg), set the long edge to 15 cells. Select dark ink to cut out the white highlight.

```sh
swift "$scripts/symbol.swift" examples/pixel-heart.svg custom.heart heart --pixel-grid 15 --ink dark
swift "$scripts/check.swift" heart
```

Use `--pixel-grid 8…128` with the original long edge for pixel art. Try 16 on a 24 × 24 sprite for a chunkier silhouette, then check symmetry and small holes. The short edge rounds to the nearest cell. The working image uses the largest integer cell size that fits within 768 pixels.

The grid keeps every corner, so omit `--tolerance`. Use the default Regular weight for exact cell boundaries. Other weights offset the edges. The system renderer can still antialias a symbol at display size.

## Keep opaque white cutouts

The [button](examples/button.svg) uses white fills for the four thread holes. Alpha alone turns it into a disk. When `--ink auto` selects alpha and brightness separates substantial areas of opaque ink, `ink-options.png` shows the selected mask first, followed by alternatives.

![Alpha selects a disk, dark selects the button with holes, light selects four dots](examples/ink-options.png)

Choose the mask that preserves the intended detail. For this button, rerun with `--ink dark` in a fresh directory.

```sh
swift "$scripts/symbol.swift" examples/button.svg custom.button button-auto
swift "$scripts/symbol.swift" examples/button.svg custom.button button-dark --ink dark
swift "$scripts/check.swift" button-dark
```

## Read small-size warnings

The checker renders each weight with AppKit at 2×. A `Review` line flags a 13 or 17 pt sample if no pixel reaches 50% opacity or if fewer separate shapes or enclosed holes survive than at 64 pt in the same weight. These are visual review prompts. Inspect the first two columns of `proof.png` and consider thickening faint strokes or widening gaps. Pixel placement and device scale can change the result.

With `--weights variable`, the generator uses filled area and total contour length to limit how much it thins the Ultralight source on fine line drawings.

## Controls and limits

Input can be PNG, JPEG, HEIC, WebP or a self-contained SVG with paths and basic shapes, up to 32 MB. By default, the mask is sampled at 768 px on the long side. SVG input is re-traced and may lose fine geometry. Expand text and external references before use. If a sandbox decodes HEIC as blank, export a PNG or JPEG first.

| Option | Effect |
| --- | --- |
| `--ink auto` | Select transparency or infer background polarity from the border. Override with `alpha`, `dark` or `light`. |
| `--threshold 1…254` | Keep pixels at or above this ink level. Lower for broken lines. Default is automatic. |
| `--min-area 0…5000` | Remove loops smaller than this many square pixels, including holes. Default 24. |
| `--tolerance 0.5…5` | Simplify the outline in pixels. Default 1.35. Reduce to keep detail. |
| `--weights regular` | Default. One monochrome drawing at S/M/L. |
| `--weights three` | Add static Light and Bold at S/M/L. Reject offsets that change the contour count. |
| `--weights variable` | Emit matching Ultralight-S, Regular-S and Black-S sources for system interpolation across nine weights and three scales. The generator tries smaller offsets if details collide and stops if it cannot preserve the contours. |
| `--layers accents` | Place the largest outline and its interior in the primary layer and exterior accents in the secondary layer. Enables hierarchical and palette rendering with regular or variable weights. |
| `--left-margin 6 --right-margin 10` | Adjust optical spacing. Each defaults to 8 Medium-scale units. Range −32 to 32. Check negative margins for collisions with adjacent text. |
| `--template 7` | Target the template format for Xcode 26 or later. The default is v4 for compatibility. |

Review the smallest size even after checks pass. Narrow gaps may close visually. Layer assignment is geometric. Check that it matches your intent. For intrinsic colors or Draw annotations, see the [Apple workflow](skills/image-to-sf-symbol/references/apple.md). Use a localized action label for icon-only controls. Test in your app for final platform-specific placement.

## Development

Run `bash tests/run.sh` with Xcode. Tests cover mask polarity, orientation, holes, weight ordering in rendered pixels, rejected inputs, overwrite protection and compilation for macOS and iOS.

The workflow draws inspiration from [custom-sf-symbol-skill](https://github.com/shenxiang11/custom-sf-symbol-skill), [Rasterless](https://github.com/dheerajponnaganti/rasterless) and [sfsymbol-generator](https://github.com/svkozak/skills). The tracing and export code is implemented here in Swift. No Apple glyphs are bundled.

[MIT license](LICENSE)
