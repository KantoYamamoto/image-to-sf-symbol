#!/usr/bin/env swift
import AppKit
import ImageIO

struct Problem: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

let usage = """
    swift symbol.swift INPUT NAME OUTPUT [--ink auto|alpha|dark|light] [--threshold 1...254]
                                        [--tolerance 0.5...5] [--min-area 0...5000] [--weights regular|three]
    OUTPUT must be a new directory. Area and tolerance are measured on a 768 px working grid.
    """

enum Ink: String { case auto, alpha, dark, light }

struct Settings {
    let source: URL
    let name: String
    let destination: URL
    var ink = Ink.auto
    var threshold: Int?
    var tolerance = 1.35
    var minArea = 24
    var threeWeights = false

    init(_ args: [String]) throws {
        guard args.count >= 3, args.count % 2 == 1 else { throw Problem(usage) }
        source = URL(fileURLWithPath: args[0])
        name = args[1]
        destination = URL(fileURLWithPath: args[2], isDirectory: true)
        guard name.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._-]{0,99}\z"#, options: .regularExpression) != nil,
            !name.hasSuffix(".")
        else { throw Problem("Use a short asset name like custom.beacon.") }
        for i in stride(from: 3, to: args.count, by: 2) {
            let value = args[i + 1]
            switch args[i] {
            case "--ink":
                guard let mode = Ink(rawValue: value) else { throw Problem(usage) }
                ink = mode
            case "--threshold":
                guard let n = Int(value), (1...254).contains(n) else { throw Problem(usage) }
                threshold = n
            case "--tolerance":
                guard let n = Double(value), (0.5...5).contains(n) else { throw Problem(usage) }
                tolerance = n
            case "--weights":
                guard ["regular", "three"].contains(value) else { throw Problem(usage) }
                threeWeights = value == "three"
            case "--min-area":
                guard let n = Int(value), (0...5000).contains(n) else { throw Problem(usage) }
                minArea = n
            default: throw Problem(usage)
            }
        }
    }
}

func loadImage(_ url: URL) throws -> NSImage {
    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
        size <= 32_000_000
    else { throw Problem("Supply an image under 32 MB.") }
    let data = try Data(contentsOf: url)
    if url.pathExtension.lowercased() == "svg" {
        guard let svg = String(data: data, encoding: .utf8),
            svg.contains("<svg"),
            svg.range(
                of:
                    #"(?i)<!DOCTYPE|<!ENTITY|<\s*(image|foreignObject|script|text|use)\b|href\s*=|@import|url\s*\("#,
                options: .regularExpression) == nil,
            let image = NSImage(data: data)
        else {
            throw Problem(
                "Use a self-contained SVG with basic shapes or paths. Expand text, references and effects first.")
        }
        return image
    }
    let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: 1536,
    ]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let type = CGImageSourceGetType(source) as String?,
        ["public.png", "public.jpeg", "public.heic", "org.webmproject.webp"].contains(type),
        let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else {
        throw Problem("Cannot decode image. Supply PNG, JPEG, HEIC, WebP or a simple SVG.")
    }
    return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
}

func bitmap(_ width: Int, _ height: Int, draw: () -> Void) throws -> NSBitmapImageRep {
    guard
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4, bitsPerPixel: 32), let context = NSGraphicsContext(bitmapImageRep: rep)
    else { throw Problem("Unable to create drawing surface.") }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.cgContext.clear(CGRect(x: 0, y: 0, width: width, height: height))
    draw()
    return rep
}

// Otsu's split, centered in a gap when the two tones are far apart.
func split(_ values: [Int]) throws -> Int {
    var counts = [Int](repeating: 0, count: 256)
    var sum = 0
    for v in values {
        counts[v] += 1
        sum += v
    }
    var total = 0
    var left = 0
    var result = 0
    var best = 0.0
    for i in 0..<255 {
        total += counts[i]
        left += counts[i] * i
        let remaining = values.count - total
        if total == 0 || remaining == 0 { continue }
        let low = Double(left) / Double(total)
        let high = Double(sum - left) / Double(remaining)
        let score = Double(total * remaining) * pow(high - low, 2)
        if score > best {
            best = score
            result = Int(((low + high) / 2).rounded())
        }
    }
    guard best > 0 else { throw Problem("No contrast. Check the background or choose another --ink.") }
    return result
}

struct Mask {
    let width: Int, height: Int
    let pixels: [Bool]
    let mode: Ink, threshold: Int

    init(_ image: NSImage, _ settings: Settings) throws {
        let size = image.size
        guard size.width > 0, size.height > 0, max(size.width, size.height).isFinite else {
            throw Problem("Image dimensions are invalid.")
        }
        let factor = 768 / max(size.width, size.height)
        guard factor.isFinite else { throw Problem("Image dimensions are too small.") }
        let w = Int((factor * size.width).rounded())
        let h = Int((factor * size.height).rounded())
        guard min(w, h) > 8 else { throw Problem("Crop to a less extreme aspect ratio.") }
        width = w
        height = h
        let raster = try bitmap(w, h) { image.draw(in: CGRect(x: 0, y: 0, width: w, height: h)) }
        guard let bytes = raster.bitmapData else { throw Problem("Cannot read pixels.") }
        var alpha = [Int]()
        var luma = [Int]()
        var border = [Int]()
        for i in 0..<(w * h) {
            let p = bytes + i * 4
            let y = (54 * Int(p[0]) + 183 * Int(p[1]) + 19 * Int(p[2])) / 256
            alpha.append(Int(p[3]))
            luma.append(y)
            if i < w || i >= w * (h - 1) || i % w == 0 || i % w == w - 1 { border.append(y) }
        }
        var ink = settings.ink
        if ink == .auto {
            if alpha.filter({ $0 < 32 }).count > w * h / 100 {
                ink = .alpha
            } else {
                let midpoint = try split(luma)
                ink = border.sorted()[border.count / 2] >= midpoint ? .dark : .light
            }
        }
        // Premultiplied RGB lets both luminance modes ignore transparent pixels.
        let values: [Int]
        switch ink {
        case .alpha, .auto: values = alpha
        case .light: values = luma
        case .dark: values = zip(alpha, luma).map { max(0, $0 - $1) }
        }
        let cutoff = try settings.threshold ?? split(values)
        mode = ink
        threshold = cutoff
        pixels = values.map { $0 >= cutoff }
        guard pixels.contains(true), pixels.contains(false) else {
            throw Problem("Mask is empty or solid. Adjust --ink or --threshold, or add padding.")
        }
    }
}

// Walk the exposed edges of filled pixels clockwise in image coordinates.
// A right turn at a diagonal contact keeps two independent loops separate.
extension Mask {
    func contours() throws -> [[CGPoint]] {
        let stride = width + 1
        var edges = [Int: [Int]]()
        for i in pixels.indices where pixels[i] {
            let x = i % width
            let y = i / width
            let a = y * stride + x
            let b = a + 1
            let c = b + stride
            let d = a + stride
            if y == 0 || !pixels[i - width] { edges[a, default: []].append(b) }
            if x == width - 1 || !pixels[i + 1] { edges[b, default: []].append(c) }
            if y == height - 1 || !pixels[i + width] { edges[c, default: []].append(d) }
            if x == 0 || !pixels[i - 1] { edges[d, default: []].append(a) }
            if edges.count > 80_000 { throw Problem("Too many edges. Simplify the image or isolate the subject.") }
        }
        var loops = [[CGPoint]]()
        for start in edges.keys.sorted() {
            while edges[start] != nil {
                var loop = [CGPoint]()
                var current = start
                var incoming = 0
                repeat {
                    loop.append(CGPoint(x: current % stride, y: current / stride))
                    guard var options = edges[current], !options.isEmpty else { throw Problem("Open edge.") }
                    let right = abs(incoming) == 1 ? incoming * stride : -incoming / stride
                    let next = options.remove(at: options.firstIndex(of: current + right) ?? 0)
                    edges[current] = options.isEmpty ? nil : options
                    incoming = next - current
                    current = next
                } while current != start
                loops.append(loop)
            }
        }
        return loops
    }
}

func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

func area(_ loop: [CGPoint]) -> CGFloat {
    var sum: CGFloat = 0
    for (a, b) in zip(loop, loop.dropFirst() + [loop[0]]) { sum += a.x * b.y - a.y * b.x }
    return abs(sum) / 2
}

// Iterative Douglas–Peucker on a ring split at its most distant vertex.
func simplify(_ loop: [CGPoint], tolerance: CGFloat) -> [CGPoint] {
    let points = loop + [loop[0]]
    var keep: Set<Int> = [0]
    var stack = [(0, loop.count)]
    while let (i, j) = stack.popLast() {
        let a = points[i]
        let b = points[j]
        let dx = b.x - a.x
        let dy = b.y - a.y
        let length2 = dx * dx + dy * dy
        var maxError = tolerance
        var pivot = i
        for k in (i + 1)..<j {
            let p = points[k]
            let dot = (p.x - a.x) * dx + (p.y - a.y) * dy
            let t = length2 == 0 ? 0 : min(1, max(0, dot / length2))
            let error = distance(p, CGPoint(x: a.x + t * dx, y: a.y + t * dy))
            if error > maxError {
                maxError = error
                pivot = k
            }
        }
        if pivot != i {
            keep.insert(pivot)
            stack.append((i, pivot))
            stack.append((pivot, j))
        }
    }
    return keep.sorted().map { points[$0] }
}

func trace(_ mask: Mask, settings: Settings) throws -> CGPath {
    let path = CGMutablePath()
    var removed = 0
    var count = 0
    var nodes = 0
    for loop in try mask.contours() {
        guard area(loop) >= CGFloat(settings.minArea) else {
            removed += 1
            continue
        }
        let p = simplify(loop, tolerance: settings.tolerance)
        let n = p.count
        guard n >= 3 else {
            removed += 1
            continue
        }
        count += 1
        nodes += n
        // Smooth gentle turns with tangent-aligned cubics. Preserve corners.
        func handle(_ i: Int, toward j: Int) -> CGPoint {
            let a = p[(i + n - 1) % n]
            let b = p[i]
            let c = p[(i + 1) % n]
            let dot = (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)
            guard dot > 0.65 * distance(a, b) * distance(b, c) else { return b }
            let scale = (j == (i + 1) % n ? 1.0 : -1.0) * distance(b, p[j]) / (3 * distance(a, c))
            return CGPoint(x: b.x + (c.x - a.x) * scale, y: b.y + (c.y - a.y) * scale)
        }
        path.move(to: p[0])
        for i in 0..<n {
            let j = (i + 1) % n
            let a = handle(i, toward: j)
            let b = handle(j, toward: i)
            if a == p[i] && b == p[j] {
                path.addLine(to: p[j])
            } else {
                path.addCurve(to: p[j], control1: a, control2: b)
            }
        }
        path.closeSubpath()
    }
    print("Contours: \(count) · nodes: \(nodes) · discarded: \(removed)")
    guard count > 0 else { throw Problem("No usable contours. Lower --min-area or --tolerance.") }
    guard count <= 128, nodes <= 3000 else {
        throw Problem("Shape too complex for an icon. Redraw the key silhouette or simplify the mask.")
    }
    return path
}

func number(_ x: CGFloat) -> String { String(format: "%.3f", Double(x)) }

func fit(_ path: CGPath, center: CGPoint, scale: CGFloat) throws -> CGPath {
    let box = path.boundingBoxOfPath
    var transform = CGAffineTransform(
        a: scale, b: 0, c: 0, d: scale,
        tx: center.x - box.midX * scale, ty: center.y - box.midY * scale)
    guard let result = path.copy(using: &transform) else { throw Problem("Cannot fit path.") }
    return result
}

func pathData(_ path: CGPath) -> String {
    var svg = ""
    path.applyWithBlock { e in
        let p = e.pointee.points
        func xy(_ i: Int) -> String { "\(number(p[i].x)) \(number(p[i].y))" }
        switch e.pointee.type {
        case .moveToPoint: svg += "M" + xy(0)
        case .addLineToPoint: svg += "L" + xy(0)
        case .addCurveToPoint: svg += "C" + xy(0) + " " + xy(1) + " " + xy(2)
        case .addQuadCurveToPoint: svg += "Q" + xy(0) + " " + xy(1)
        case .closeSubpath: svg += "Z"
        @unknown default: break
        }
    }
    return svg
}

// Change stroke mass at the boundary without rescaling the underlying drawing.
func variants(_ base: CGPath, three: Bool) throws -> [(String, CGFloat, CGPath)] {
    let regular: (String, CGFloat, CGPath) = ("Regular", 1449.84, base)
    guard three else { return [regular] }
    guard #available(macOS 13, *) else { throw Problem("Extra weights require macOS 13 or later.") }
    func loops(_ path: CGPath) -> Int {
        var n = 0
        path.applyWithBlock { if $0.pointee.type == .moveToPoint { n += 1 } }
        return n
    }
    let band = base.copy(strokingWithWidth: 2.6, lineCap: .round, lineJoin: .round, miterLimit: 2)
    let light = base.subtracting(band)
    let bold = base.union(band)
    guard !light.isEmpty, loops(light) == loops(base), loops(bold) == loops(base) else {
        throw Problem("An offset changed the contour count. Widen narrow gaps or retry with --weights regular.")
    }
    return [("Light", 1153.13, light), regular, ("Bold", 2339.98, bold)]
}

func symbolSVG(_ path: CGPath, three: Bool) throws -> String {
    let bounds = path.boundingBoxOfPath
    let regular = min(88 / bounds.height, 125 / bounds.width)
    let base = try fit(path, center: .zero, scale: regular)
    let weights = try variants(base, three: three)
    var guides = ""
    var shapes = ""
    for (size, baseline, ratio) in [("S", 696.0, 0.783), ("M", 1126.0, 1.0), ("L", 1556.0, 1.29)] {
        for (label, y) in [("Baseline", baseline), ("Capline", baseline - 70.46)] {
            guides += "<line id=\"\(label)-\(size)\" x1=\"263\" x2=\"3036\" y1=\"\(y)\" y2=\"\(y)\"/>\n"
        }
        for (weight, x, drawing) in weights {
            let id = weight + "-" + size
            let half = (base.boundingBoxOfPath.width / 2 + 8) * ratio
            let glyph = try fit(drawing, center: CGPoint(x: 0, y: -35.23), scale: ratio)
            for (side, pos) in [("left", x - half), ("right", x + half)] {
                guides +=
                    "<line id=\"\(side)-margin-\(id)\" x1=\"\(number(pos))\" x2=\"\(number(pos))\" y1=\"\(baseline-105)\" y2=\"\(baseline+35)\"/>\n"
            }
            shapes += """
                <g id="\(id)" transform="matrix(1 0 0 1 \(x) \(baseline))">
                <path d="\(pathData(glyph))"/>
                </g>\n
                """
        }
    }
    return """
        <svg xmlns="http://www.w3.org/2000/svg" width="3300" height="2200" viewBox="0 0 3300 2200">
        <g id="Notes"><text id="template-version" x="263" y="1933">Template v.4.0</text></g>
        <g id="Guides" stroke="#27aae1" stroke-width="0.5">
        \(guides)</g>
        <g id="Symbols" fill="black">
        \(shapes)</g>
        </svg>
        """
}

func preview(_ path: CGPath, mask: Mask) throws -> Data {
    let w = mask.width
    let h = mask.height
    let raster = try bitmap(w, h) {
        let cg = NSGraphicsContext.current!.cgContext
        cg.setFillColor(gray: 1, alpha: 1)
        cg.fill(CGRect(x: 0, y: 0, width: w, height: h))
        cg.translateBy(x: 0, y: CGFloat(h))
        cg.scaleBy(x: 1, y: -1)
        cg.addPath(path)
        cg.setFillColor(gray: 0, alpha: 1)
        cg.fillPath()
    }
    var intersection = 0
    var union = 0
    guard let data = raster.bitmapData else { throw Problem("Cannot read preview.") }
    for i in mask.pixels.indices {
        let covered = data[i * 4] < 128
        if covered && mask.pixels[i] { intersection += 1 }
        if covered || mask.pixels[i] { union += 1 }
    }
    let overlap = Double(intersection) / Double(union)
    print(String(format: "Vector / selected mask overlap (IoU): %.2f%%", overlap * 100))
    if overlap < 0.97 { print("Review lost detail. Try a smaller --tolerance or --min-area.") }
    guard let png = raster.representation(using: .png, properties: [:]) else {
        throw Problem("PNG encoding failed.")
    }
    return png
}

func build(_ options: Settings) throws {
    let fm = FileManager.default
    let out = options.destination
    guard !fm.fileExists(atPath: out.path) else { throw Problem("Output already exists. Choose a new directory.") }
    let mask = try Mask(loadImage(options.source), options)
    print("Ink: \(mask.mode.rawValue) · threshold: \(mask.threshold)")
    let path = try trace(mask, settings: options)
    let png = try preview(path, mask: mask)
    let svg = try symbolSVG(path, three: options.threeWeights)
    let name = options.name
    let staging = out.deletingLastPathComponent().appendingPathComponent(".symbol-" + UUID().uuidString)
    let catalog = staging.appendingPathComponent("Assets.xcassets")
    let asset = catalog.appendingPathComponent(name + ".symbolset")
    try fm.createDirectory(at: asset, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: staging) }
    let info = ["author": "xcode", "version": 1] as [String: Any]
    let symbols = [["idiom": "universal", "filename": name + ".svg"]]
    for (dir, json) in [(catalog, ["info": info] as [String: Any]), (asset, ["info": info, "symbols": symbols])] {
        try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys])
            .write(to: dir.appendingPathComponent("Contents.json"))
    }
    try svg.write(to: asset.appendingPathComponent(name + ".svg"), atomically: true, encoding: .utf8)
    try png.write(to: staging.appendingPathComponent("preview.png"))
    try fm.moveItem(at: staging, to: out)
    print(out.appendingPathComponent("Assets.xcassets/\(name).symbolset").path)
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--help"] { print(usage) } else { try build(Settings(args)) }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
