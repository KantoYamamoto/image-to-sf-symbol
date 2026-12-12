# Working with Apple’s symbol tools

## Reference and availability

On a Mac with the SF Symbols 27 app in Applications, its bundled CLI can find a reference and show deployment availability. Check the local help if options differ. Use the app’s search field when the tool is absent.

```sh
sf="/Applications/SF Symbols.app/Contents/Executables/sfsymbols"
"$sf" search --limit 5 --show-availability lighthouse
"$sf" search --match-style exactName --show-availability circle
```

Check the intended deployment targets. Use a reference for optical comparison. If the user wants their own image converted, keep that design. In the app, select an editable symbol with similar proportions and use **File → Duplicate as Custom Symbol** and **File → Export Template** to compare guides. Keep the reference outside the deliverable.

Follow [HIG — SF Symbols](https://developer.apple.com/design/human-interface-guidelines/sf-symbols) and [HIG — Icons](https://developer.apple.com/design/human-interface-guidelines/icons). Give an icon-only button a localized action label. For a status indicator describe the state. Check the result with VoiceOver and larger text in the destination app. Mirror directional actions where appropriate, preserving the orientation of real-world objects.

## Verify the artwork

Use **File → Validate Templates** on the generated SVG in SF Symbols when available. The script’s Xcode and AppKit checks are separate. Keep the version, guides and group IDs intact when editing. Use closed filled paths and at least seven decimal places when exporting edited geometry. Remove hidden geometry. With interpolation, preserve command order, winding, start points and corresponding controls across Ultralight-S, Regular-S and Black-S.

- [Creating custom SF Symbols](https://developer.apple.com/documentation/technologyoverviews/creating-custom-sf-symbols)
- [WWDC21 — Create custom symbols](https://developer.apple.com/videos/play/wwdc2021/10250/)

## Annotate and distribute

The accents option groups the largest outline and its contents together. It assigns exterior pieces to the secondary layer. Test the assignment in both palette and monochrome. The two proof colors are examples chosen by the checker. No brand colors are embedded.

For manual refinement, keep an editable copy of the template and import it into the SF Symbols app. In Gallery, use the Rendering Inspector to assign paths to layers. Hierarchical and palette share the hierarchy. Use Multicolor for intrinsic colors. Draw overlapping objects as whole shapes before annotating their stacking or erase behavior. A traced silhouette cannot recover hidden contours.

For Draw On/Off, use the Animation Inspector to add a start and end guide point on each participating path. Add intermediate points where the motion strays. Review timing and direction across weights and check Reduce Motion behavior in the app. Variable color needs multiple layers and an explicit choice of which ones respond to progress. The generator does not author these effects.

Choose **File → Export Symbol** to deliver annotations to Xcode. **Export Template** is for editing and omits annotations. Preserve the previous version, check Xcode compatibility and compile the exported symbol in the destination project. Passing an annotated file through the tracer flattens it.

- [Annotating custom SF Symbols](https://developer.apple.com/documentation/technologyoverviews/annotating-custom-sf-symbols)
- [WWDC25 — What’s new in SF Symbols 7](https://developer.apple.com/videos/play/wwdc2025/337/?time=482)
- [Current SF Symbols app and resources](https://developer.apple.com/sf-symbols/)
