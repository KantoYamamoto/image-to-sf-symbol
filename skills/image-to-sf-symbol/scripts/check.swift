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

func proof(_ image: NSImage, weights: Bool) throws -> Data {
    let width = 1080
    let height = weights ? 540 : 360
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
    cg.scaleBy(x: 2, y: 2)
    let half = CGFloat(height) / 4
    let rows: [(String, NSFont.Weight)] =
        weights
        ? [("Light", .light), ("Regular", .regular), ("Bold", .bold)] : [("Regular", .regular)]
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
                    .applying(.init(paletteColors: [ink]))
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
    guard let png = rep.representation(using: .png, properties: [:]) else { throw Failure("Cannot encode proof.") }
    return png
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
    try proof(image, weights: svg.contains("id=\"Bold-M\"")).write(to: destination, options: .withoutOverwriting)
    print("AppKit rendered \(name) at 13, 17, 24, 32 and 40 pt: \(destination.path)")
}

do {
    guard CommandLine.arguments.count == 2 else { throw Failure("Usage: swift check.swift OUTPUT") }
    try verify(URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true))
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
