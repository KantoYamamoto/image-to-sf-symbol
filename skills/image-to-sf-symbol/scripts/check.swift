#!/usr/bin/env swift
import AppKit

struct Failure: Error, CustomStringConvertible {
    var description: String
    init(_ message: String) { description = message }
}

// A real resource bundle exercises AppKit's asset lookup and symbol renderer.
func compile(_ catalog: URL, into bundle: URL) throws {
    let contents = bundle.appendingPathComponent("Contents")
    let resources = contents.appendingPathComponent("Resources")
    try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
    let info = ["CFBundleIdentifier": "local.symbol.preview", "CFBundlePackageType": "BNDL"]
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        .write(to: contents.appendingPathComponent("Info.plist"))
    let compiler = Process()
    compiler.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    compiler.arguments = [
        "actool", "--platform", "macosx", "--minimum-deployment-target", "13.0",
        "--warnings", "--errors", "--output-format", "human-readable-text",
        "--compile", resources.path, catalog.path,
    ]
    try compiler.run()
    compiler.waitUntilExit()
    guard compiler.terminationStatus == 0 else {
        throw Failure("actool failed. Select a full Xcode installation.")
    }
}

typealias Row = (String, NSFont.Weight)

func rows(for svg: String) -> [Row] {
    if svg.contains("id=\"Ultralight-S\"") && svg.contains("id=\"Black-S\"") {
        return [
            ("Ultralight", .ultraLight), ("Thin", .thin), ("Light", .light),
            ("Regular", .regular), ("Medium", .medium), ("Semibold", .semibold),
            ("Bold", .bold), ("Heavy", .heavy), ("Black", .black),
        ]
    }
    if svg.contains("id=\"Bold-M\"") { return [("Light", .light), ("Regular", .regular), ("Bold", .bold)] }
    return [("Regular", .regular)]
}

func surface(width: Int, height: Int, draw: () throws -> Void) throws -> NSBitmapImageRep {
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4, bitsPerPixel: 32), let context = NSGraphicsContext(bitmapImageRep: rep)
    else { throw Failure("Unable to create preview.") }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: width, height: height))
    cg.scaleBy(x: 2, y: 2)
    try draw()
    return rep
}

func proof(_ image: NSImage, rows: [Row], alignment: Bool, accents: Bool) throws -> Data {
    let width = 1080
    let height = alignment ? (rows.count + 1) * 112 : max(360, rows.count * 180)
    let rep = try surface(width: width, height: height) {
        let half = CGFloat(height) / 4
        if alignment {
            try drawAlignment(image, rows: rows, height: CGFloat(height) / 2)
        } else {
            let orange = NSColor(red: 0.76, green: 0.31, blue: 0.02, alpha: 1)
            for dark in [false, true] {
                let bottom = dark ? 0 : half
                let ink = dark ? NSColor.white : NSColor(red: 0.08, green: 0.13, blue: 0.24, alpha: 1)
                let paper = dark ? NSColor(red: 0.08, green: 0.13, blue: 0.24, alpha: 1) : .white
                paper.setFill()
                CGRect(x: 0, y: bottom, width: 540, height: half).fill()
                for (index, row) in rows.enumerated() {
                    let y = bottom + half * (1 - (CGFloat(index) + 0.5) / CGFloat(rows.count))
                    (row.0 as NSString).draw(
                        at: CGPoint(x: 24, y: y - 8),
                        withAttributes: [
                            .font: NSFont.systemFont(ofSize: 13, weight: row.1), .foregroundColor: ink,
                        ])
                    for (column, size) in [13.0, 17, 24, 32, 40].enumerated() {
                        let style = NSImage.SymbolConfiguration(pointSize: size, weight: row.1, scale: .medium)
                            .applying(
                                .init(paletteColors: accents ? [ink, dark ? .systemYellow : orange] : [ink]))
                        guard let icon = image.withSymbolConfiguration(style), icon.size.width > 0 else {
                            throw Failure("AppKit could not configure the symbol.")
                        }
                        let x = 145.0 + CGFloat(column) * 85
                        icon.draw(
                            at: CGPoint(x: x - icon.size.width / 2, y: y - icon.size.height / 2),
                            from: .zero, operation: .sourceOver, fraction: 1)
                    }
                }
            }
        }
    }
    guard let png = rep.representation(using: .png, properties: [:]) else { throw Failure("Cannot encode proof.") }
    return png
}

// Use the symbol's own baseline. Centering its bounding box would conceal
// bad guides. The reference letters use the same weight and size as the image.
func drawAlignment(_ image: NSImage, rows: [Row], height: CGFloat) throws {
    let ink = NSColor(red: 0.08, green: 0.13, blue: 0.24, alpha: 1)
    NSColor.white.setFill()
    CGRect(x: 0, y: 0, width: 540, height: height).fill()
    let scales: [(String, NSImage.SymbolScale)] = [("Small", .small), ("Medium", .medium), ("Large", .large)]
    for (column, item) in scales.enumerated() {
        let x = CGFloat(170 + column * 142)
        let label = item.0 as NSString
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: ink,
        ]
        label.draw(
            at: CGPoint(x: x - label.size(withAttributes: style).width / 2, y: height - 36), withAttributes: style)
        for (index, row) in rows.enumerated() {
            let baseline = height - 92 - CGFloat(index) * 56
            let font = NSFont.systemFont(ofSize: 24, weight: row.1)
            if column == 0 {
                (row.0 as NSString).draw(at: CGPoint(x: 14, y: baseline + 1), withAttributes: style)
            }
            let config = NSImage.SymbolConfiguration(pointSize: 24, weight: row.1, scale: item.1)
                .applying(.init(paletteColors: [ink]))
            guard let icon = image.withSymbolConfiguration(config) else { throw Failure("Missing symbol.") }
            let box = icon.alignmentRect
            guard box.width > 0, box.height > 0 else { throw Failure("Invalid alignment rectangle.") }
            NSColor(red: 0.72, green: 0.82, blue: 0.91, alpha: 1).setFill()
            for y in [baseline, baseline + font.capHeight] {
                CGRect(x: x - 63, y: y, width: 126, height: 0.5).fill()
            }
            icon.draw(
                at: CGPoint(x: x - box.midX, y: baseline - box.minY), from: .zero, operation: .sourceOver,
                fraction: 1)
            let style: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink]
            let letter = "A" as NSString
            let left = x - box.width / 2 - letter.size(withAttributes: style).width
            for origin in [left, x + box.width / 2] {
                letter.draw(at: CGPoint(x: origin, y: baseline + font.descender), withAttributes: style)
            }
        }
    }
}

// Measure the rendered symbol at 2×, including the interpolation selected by AppKit.
// Diagonally adjacent ink stays connected, while a gap needs a clear pixel-wide path.
func regions(_ pixels: [Bool], width: Int, ink: Bool) -> Int {
    var visited = [Bool](repeating: false, count: pixels.count)
    var count = 0
    let offsets =
        ink ? [-width - 1, -width, -width + 1, -1, 1, width - 1, width, width + 1] : [-width, -1, 1, width]
    for start in pixels.indices where pixels[start] == ink && !visited[start] {
        count += 1
        var pending = [start]
        visited[start] = true
        while let i = pending.popLast() {
            for step in offsets {
                let j = i + step
                guard pixels.indices.contains(j), abs(i % width - j % width) <= 1,
                    pixels[j] == ink, !visited[j]
                else { continue }
                visited[j] = true
                pending.append(j)
            }
        }
    }
    return count
}

struct Detail {
    let parts: Int, holes: Int
}

func detail(_ image: NSImage, weight: NSFont.Weight, size: CGFloat) throws -> Detail {
    let style = NSImage.SymbolConfiguration(pointSize: size, weight: weight, scale: .medium)
        .applying(.init(paletteColors: [.black]))
    guard let icon = image.withSymbolConfiguration(style) else { throw Failure("Missing symbol.") }
    // Leave a transparent border so the exterior is exactly one background region.
    let w = Int(ceil(icon.size.width)) * 2 + 4
    let h = Int(ceil(icon.size.height)) * 2 + 4
    let rep = try surface(width: w, height: h) {
        icon.draw(
            at: CGPoint(x: CGFloat(w) / 4 - icon.size.width / 2, y: CGFloat(h) / 4 - icon.size.height / 2),
            from: .zero, operation: .sourceOver, fraction: 1)
    }
    guard let bytes = rep.bitmapData else { throw Failure("Unable to sample the symbol.") }
    let alpha = withExtendedLifetime(rep) { (0..<(w * h)).map { bytes[4 * $0 + 3] } }
    let pixels = alpha.map { $0 >= 128 }
    return Detail(
        parts: regions(pixels, width: w, ink: true),
        holes: regions(pixels, width: w, ink: false) - 1)
}

func smallSizeWarnings(_ image: NSImage, rows: [Row]) throws -> [String] {
    let references = try rows.map { try detail(image, weight: $0.1, size: 64) }
    var warnings = [String]()
    for size in [13, 17] {
        var faint = [String]()
        var merged = [String]()
        var lostHoles = [String]()
        for ((label, weight), reference) in zip(rows, references) {
            let small = try detail(image, weight: weight, size: CGFloat(size))
            if small.parts == 0 {
                faint.append(label)
                continue
            }
            if small.parts < reference.parts { merged.append(label) }
            if small.holes < reference.holes { lostHoles.append(label) }
        }
        for (issue, labels) in [
            ("faint strokes", faint), ("fewer separate shapes", merged),
            ("fewer openings", lostHoles),
        ] where !labels.isEmpty {
            warnings.append("Review \(size) pt in proof.png · \(issue) · \(labels.joined(separator: ", "))")
        }
    }
    return warnings
}

func verify(_ output: URL) throws {
    let fm = FileManager.default
    let catalog = output.appendingPathComponent("Assets.xcassets")
    let sets = try fm.contentsOfDirectory(at: catalog, includingPropertiesForKeys: nil)
        .filter { $0.pathExtension == "symbolset" }
    guard sets.count == 1 else { throw Failure("Expected one symbol set in the generated catalog.") }
    let name = sets[0].deletingPathExtension().lastPathComponent
    let svg = try String(contentsOf: sets[0].appendingPathComponent(name + ".svg"), encoding: .utf8)
    let bundle = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bundle")
    defer { try? fm.removeItem(at: bundle) }
    try compile(catalog, into: bundle)
    guard let image = Bundle(url: bundle)?.image(forResource: name) else {
        throw Failure("AppKit could not load \(name) from Assets.car.")
    }
    let destination = output.appendingPathComponent("proof.png")
    let alignment = output.appendingPathComponent("alignment.png")
    guard !fm.fileExists(atPath: destination.path), !fm.fileExists(atPath: alignment.path) else {
        throw Failure("A proof already exists. Check a fresh output directory.")
    }
    let weights = rows(for: svg)
    let accents = svg.contains("hierarchical-1:secondary")
    let warnings = try smallSizeWarnings(image, rows: weights)
    let chart = try proof(image, rows: weights, alignment: true, accents: accents)
    try proof(image, rows: weights, alignment: false, accents: accents).write(
        to: destination, options: .withoutOverwriting)
    try chart.write(to: alignment, options: .withoutOverwriting)
    print("Text alignment · \(weights.count) weights × 3 scales: \(alignment.path)")
    print("AppKit rendered \(name) at 13, 17, 24, 32 and 40 pt: \(destination.path)")
    for warning in warnings { print(warning) }
}

do {
    guard CommandLine.arguments.count == 2 else { throw Failure("Usage: swift check.swift OUTPUT") }
    try verify(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
