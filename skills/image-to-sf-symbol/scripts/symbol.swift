#!/usr/bin/env swift
import AppKit
import ImageIO

struct Problem: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

let usage = """
    swift symbol.swift INPUT NAME OUTPUT [--ink auto|alpha|dark|light] [--threshold 1...254]
                                        [--tolerance 0.5...5 | --pixel-grid 8...128] [--min-area 0...5000] [--weights regular|three|variable]
                                        [--layers single|accents] [--template 4|7] [--left-margin N] [--right-margin N]
    OUTPUT must be a new directory. --pixel-grid sets cells along the longer edge.
    Area and tolerance are measured in working pixels (768 px or the largest whole-cell multiple below it).
    """

enum Ink: String { case auto, alpha, dark, light }

enum Weights: String { case regular, three, variable }

struct Settings {
    let source: URL
    let name: String
    let destination: URL
    var ink = Ink.auto
    var threshold: Int?
    var tolerance = 1.35
    var pixelGrid: Int?
    var minArea = 24
    var weights = Weights.regular
    var accents = false
    var template = 4
    var leftMargin: CGFloat = 8
    var rightMargin: CGFloat = 8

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
            case "--pixel-grid":
                guard let n = Int(value), (8...128).contains(n) else { throw Problem(usage) }
                pixelGrid = n
            case "--tolerance":
                guard let n = Double(value), (0.5...5).contains(n) else { throw Problem(usage) }
                tolerance = n
            case "--weights":
                guard let selection = Weights(rawValue: value) else { throw Problem(usage) }
                weights = selection
            case "--layers":
                guard ["single", "accents"].contains(value) else { throw Problem(usage) }
                accents = value == "accents"
            case "--template":
                guard let n = Int(value), [4, 7].contains(n) else { throw Problem(usage) }
                template = n
            case "--left-margin", "--right-margin":
                guard let n = Double(value), (-32...32).contains(n) else { throw Problem(usage) }
                if args[i] == "--left-margin" { leftMargin = n } else { rightMargin = n }
            case "--min-area":
                guard let n = Int(value), (0...5000).contains(n) else { throw Problem(usage) }
                minArea = n
            default: throw Problem(usage)
            }
        }
        if pixelGrid != nil && args.dropFirst(3).contains("--tolerance") {
            throw Problem("Pixel tracing keeps every grid corner. Omit --tolerance or omit --pixel-grid.")
        }
        guard !(accents && weights == .three) else {
            throw Problem(
                "Accent layers need stable contour order. Use --weights regular or variable, or --layers single.")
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

// Both the comparison sheet and the exported symbol use this same thresholding step.
struct Selection {
    let mode: Ink, threshold: Int
    let pixels: [Bool]

    init(_ ink: Ink, alpha: [Int], luma: [Int], threshold: Int?) throws {
        let values: [Int]
        // Premultiplied RGB lets both luminance modes ignore transparent pixels.
        switch ink {
        case .alpha: values = alpha
        case .light: values = luma
        case .dark: values = zip(alpha, luma).map { max(0, $0 - $1) }
        case .auto: throw Problem("Choose an ink before thresholding.")
        }
        let cutoff = try threshold ?? split(values)
        mode = ink
        self.threshold = cutoff
        pixels = values.map { $0 >= cutoff }
        guard pixels.contains(true), pixels.contains(false) else {
            throw Problem("Mask is empty or solid. Adjust --ink or --threshold, or add padding.")
        }
    }
}

struct Mask {
    let width: Int, height: Int
    let selected: Selection
    var pixels: [Bool] { selected.pixels }
    let alternatives: [Selection]

    init(_ image: NSImage, _ settings: Settings) throws {
        let size = image.size
        guard size.width > 0, size.height > 0, max(size.width, size.height).isFinite else {
            throw Problem("Image dimensions are invalid.")
        }
        let longEdge = settings.pixelGrid ?? 768
        let factor = CGFloat(longEdge) / max(size.width, size.height)
        guard factor.isFinite else { throw Problem("Image dimensions are too small.") }
        let columns = Int((factor * size.width).rounded())
        let rows = Int((factor * size.height).rounded())
        let cell = 768 / longEdge
        let w = columns * cell
        let h = rows * cell
        guard min(w, h) > 8 else { throw Problem("Crop to a less extreme aspect ratio or use a larger grid.") }
        width = w
        height = h
        let raster = try bitmap(columns, rows) {
            if settings.pixelGrid != nil {
                NSGraphicsContext.current?.imageInterpolation = .none
                NSGraphicsContext.current?.cgContext.setShouldAntialias(false)
            }
            image.draw(in: CGRect(x: 0, y: 0, width: columns, height: rows))
        }
        if settings.pixelGrid != nil { print("Pixel grid: \(columns) × \(rows) · cell: \(cell) px") }
        guard let bytes = raster.bitmapData else { throw Problem("Cannot read pixels.") }
        var alpha = [Int]()
        var luma = [Int]()
        var border = [Int]()
        for i in 0..<(w * h) {
            // Expand each sample to a whole square. Never blend neighboring cells.
            let sample = cell == 1 ? i : (i / w / cell) * columns + (i % w / cell)
            let p = bytes + sample * 4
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
        selected = try Selection(ink, alpha: alpha, luma: luma, threshold: settings.threshold)
        // Only flag meaningful splits inside the opaque foreground. Ignoring
        // translucent edges avoids comparing a flat mark to its antialiasing.
        guard settings.ink == .auto, ink == .alpha else {
            alternatives = []
            return
        }
        let solid = alpha.indices.filter { alpha[$0] >= 240 }
        let tones = solid.map { luma[$0] }
        guard let low = tones.min(), let high = tones.max(), high - low > 32 else {
            alternatives = []
            return
        }
        let minimum = max(24, solid.count / 100)
        alternatives = [Ink.dark, .light].compactMap { mode in
            guard let candidate = try? Selection(mode, alpha: alpha, luma: luma, threshold: settings.threshold)
            else { return nil }
            var kept = 0
            for i in solid where candidate.pixels[i] { kept += 1 }
            return min(kept, solid.count - kept) >= minimum ? candidate : nil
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

func signedArea(_ loop: [CGPoint]) -> CGFloat {
    var sum: CGFloat = 0
    for (a, b) in zip(loop, loop.dropFirst() + [loop[0]]) { sum += a.x * b.y - a.y * b.x }
    return sum / 2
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

func trace(_ mask: Mask, settings: Settings) throws -> [[CGPoint]] {
    var rings = [[CGPoint]]()
    var removed = 0
    var nodes = 0
    for loop in try mask.contours() {
        guard abs(signedArea(loop)) >= CGFloat(settings.minArea) else {
            removed += 1
            continue
        }
        let p: [CGPoint]
        if settings.pixelGrid != nil {
            // Keep every right-angle turn, including one-cell notches.
            p = loop.indices.compactMap { i in
                let a = loop[(i + loop.count - 1) % loop.count]
                let b = loop[(i + 1) % loop.count]
                return a.x != b.x && a.y != b.y ? loop[i] : nil
            }
        } else {
            p = simplify(loop, tolerance: settings.tolerance)
        }
        let n = p.count
        guard n >= 3 else {
            removed += 1
            continue
        }
        rings.append(p)
        nodes += n
    }
    print("Contours: \(rings.count) · nodes: \(nodes) · discarded: \(removed)")
    guard rings.count > 0 else { throw Problem("No usable contours. Lower --min-area or --tolerance.") }
    guard rings.count <= 128, nodes <= 3000 else {
        throw Problem(
            "Limit exceeded (128 contours, 3000 nodes). Simplify the drawing or raise --min-area for specks.")
    }
    return rings
}

// In image coordinates ink is on the right of every directed edge, including
// holes. Move the vertex along the bisector of the two outward normals.
func displaced(_ p: [CGPoint], by amount: CGFloat) throws -> [CGPoint] {
    guard amount != 0 else { return p }
    let n = p.count
    let normals = (0..<n).map { i -> CGPoint in
        let a = p[i]
        let b = p[(i + 1) % n]
        let length = distance(a, b)
        return CGPoint(x: (b.y - a.y) / length, y: (a.x - b.x) / length)
    }
    var shifted = try (0..<n).map { i in
        let a = normals[(i + n - 1) % n]
        let b = normals[i]
        let divisor = 1 + a.x * b.x + a.y * b.y
        guard divisor > 0.1 else { throw Problem("Acute corner. Simplify or use --weights regular.") }
        let step = amount / divisor
        return CGPoint(x: p[i].x + (a.x + b.x) * step, y: p[i].y + (a.y + b.y) * step)
    }
    // Limit compression along short edges at rounded corners. Share the
    // correction between both endpoints so the contour order is unchanged.
    for _ in 0..<4 {
        for i in p.indices {
            let j = (i + 1) % n
            let dx = p[j].x - p[i].x
            let dy = p[j].y - p[i].y
            let projected = (shifted[j].x - shifted[i].x) * dx + (shifted[j].y - shifted[i].y) * dy
            let ratio = projected / (dx * dx + dy * dy)
            if ratio < 0.25 {
                let correction = (0.25 - ratio) / 2
                shifted[i].x -= correction * dx
                shifted[i].y -= correction * dy
                shifted[j].x += correction * dx
                shifted[j].y += correction * dy
            }
        }
    }
    return shifted
}

func draw(_ rings: [[CGPoint]], offset: CGFloat = 0) throws -> CGPath {
    let path = CGMutablePath()
    for original in rings {
        let p = try displaced(original, by: offset)
        let n = p.count
        // Smooth gentle turns with tangent-aligned cubics. Preserve corners.
        func handle(_ i: Int, toward j: Int) -> CGPoint {
            let a = original[(i + n - 1) % n]
            let b = original[i]
            let c = original[(i + 1) % n]
            let dot = (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)
            guard dot > 0.65 * distance(a, b) * distance(b, c) else { return p[i] }
            let scale = (j == (i + 1) % n ? 1.0 : -1.0) * distance(p[i], p[j]) / (3 * distance(a, c))
            return CGPoint(x: p[i].x + (c.x - a.x) * scale, y: p[i].y + (c.y - a.y) * scale)
        }
        path.move(to: p[0])
        for i in 0..<n {
            let j = (i + 1) % n
            let a = handle(i, toward: j)
            let b = handle(j, toward: i)
            let dx = original[j].x - original[i].x
            let dy = original[j].y - original[i].y
            guard (p[j].x - p[i].x) * dx + (p[j].y - p[i].y) * dy > 0 else {
                throw Problem("An edge collapsed. Simplify the outline or use --weights three or regular.")
            }
            if a == p[i] && b == p[j] {
                path.addLine(to: p[j])
            } else {
                path.addCurve(to: p[j], control1: a, control2: b)
            }
        }
        path.closeSubpath()
    }
    return path
}

func number(_ x: CGFloat) -> String { String(format: "%.7f", Double(x)) }

func fit(_ path: CGPath, center: CGPoint, scale: CGFloat) throws -> CGPath {
    let box = path.boundingBoxOfPath
    var transform = CGAffineTransform(
        a: scale, b: 0, c: 0, d: scale,
        tx: center.x - box.midX * scale, ty: center.y - box.midY * scale)
    guard let result = path.copy(using: &transform) else { throw Problem("Cannot fit path.") }
    return result
}

func pathData(_ path: CGPath) throws -> [String] {
    var contours = [String]()
    var svg = ""
    path.applyWithBlock { e in
        let p = e.pointee.points
        func xy(_ i: Int) -> String { "\(number(p[i].x)) \(number(p[i].y))" }
        switch e.pointee.type {
        case .moveToPoint: svg += "M" + xy(0)
        case .addLineToPoint: svg += "L" + xy(0)
        case .addCurveToPoint: svg += "C" + xy(0) + " " + xy(1) + " " + xy(2)
        case .addQuadCurveToPoint: svg += "Q" + xy(0) + " " + xy(1)
        case .closeSubpath:
            contours.append(svg + "Z")
            svg = ""
        @unknown default: break
        }
    }
    guard !contours.isEmpty, svg.isEmpty else { throw Problem("Symbol outlines must be closed.") }
    return contours
}

typealias Variant = (weight: String, column: CGFloat, path: CGPath)

// Change stroke mass at the boundary without rescaling the underlying drawing.
func variants(_ base: CGPath, rings: [[CGPoint]], scale: CGFloat, mode: Weights) throws -> [Variant] {
    let regular: Variant = ("Regular", 1449.84, base)
    guard mode != .regular else { return [regular] }
    guard #available(macOS 13, *) else { throw Problem("Extra weights require macOS 13 or later.") }
    func loops(_ path: CGPath) -> Int {
        var n = 0
        path.applyWithBlock { if $0.pointee.type == .moveToPoint { n += 1 } }
        return n
    }
    if mode == .variable {
        // A Boolean stroke offset changes the point count. Reuse the original
        // ring order and segment types for every interpolation source instead.
        func commands(_ path: CGPath) -> [CGPathElementType] {
            var sequence = [CGPathElementType]()
            path.applyWithBlock { sequence.append($0.pointee.type) }
            return sequence
        }
        let reference = commands(base)
        func source(_ amount: CGFloat) throws -> CGPath {
            let shifted = try draw(rings, offset: amount / scale)
            let result = try fit(shifted, center: .zero, scale: scale)
            guard commands(result) == reference,
                loops(result.normalized(using: .winding)) == rings.count
            else {
                throw Problem("Weight change merged or split contours. Try --weights three or regular.")
            }
            return result
        }
        guard loops(base.normalized(using: .winding)) == rings.count else {
            throw Problem("Regular has intersecting contours. Separate the paths before interpolating.")
        }
        // Insetting by d removes approximately perimeter × d of ink. Limit
        // this to half the net ink area so thin drawings survive Ultralight.
        // Hole boundaries add to the perimeter but subtract from the area.
        let inkArea = abs(rings.map(signedArea).reduce(0, +))
        var perimeter: CGFloat = 0
        for ring in rings {
            for (a, b) in zip(ring, ring.dropFirst() + [ring[0]]) { perimeter += distance(a, b) }
        }
        let insetLimit = inkArea * scale / (2 * perimeter)
        func extreme(_ direction: CGFloat) throws -> CGPath {
            let limit = direction < 0 ? min(2.4, insetLimit) : 2.4
            let radii = [limit] + [2.0, 1.7, 1.4].filter { $0 < limit }
            for radius in radii {
                if let result = try? source(radius * direction) {
                    print(String(format: "Boundary offset: %.3f at medium scale", radius * direction))
                    return result
                }
            }
            throw Problem(
                "Cannot preserve the contours across weights. Simplify or use --weights three or regular.")
        }
        let ultralight = try extreme(-1)
        let black = try extreme(1)
        return [("Ultralight", 559.711, ultralight), regular, ("Black", 2933.4, black)]
    }
    let band = base.copy(strokingWithWidth: 2.6, lineCap: .round, lineJoin: .round, miterLimit: 2)
    let light = base.subtracting(band)
    let bold = base.union(band)
    guard !light.isEmpty, loops(light) == loops(base), loops(bold) == loops(base) else {
        throw Problem("An offset changed the contour count. Widen narrow gaps or retry with --weights regular.")
    }
    return [("Light", 1153.13, light), regular, ("Bold", 2339.98, bold)]
}

// Assign subpaths once before offsetting. Nested holes stay in the same
// compound path as their outer contour across all interpolation sources.
func primaryContours(_ rings: [[CGPoint]], settings: Settings) throws -> Set<Int>? {
    guard settings.accents else { return nil }
    let areas = rings.map { abs(signedArea($0)) }
    guard let main = areas.indices.max(by: { areas[$0] < areas[$1] }) else { throw Problem("Empty shape.") }
    let outline = try draw([rings[main]])
    let group = Set(rings.indices.filter { $0 == main || outline.contains(rings[$0][0]) })
    guard group.count < rings.count else {
        throw Problem("No separate accents outside the main outline. Use --layers single.")
    }
    return group
}

func svgPaths(_ path: CGPath, primary: Set<Int>?, contourCount: Int) throws -> String {
    let parts = try pathData(path)
    guard let primary else { return "<path d=\"\(parts.joined())\"/>" }
    guard parts.count == contourCount else { throw Problem("Layer count changed.") }
    var main = ""
    var accents = ""
    for i in parts.indices {
        if primary.contains(i) { main += parts[i] } else { accents += parts[i] }
    }
    return """
        <path class="monochrome-0 hierarchical-0:primary" d="\(main)"/>
        <path class="monochrome-1 hierarchical-1:secondary" d="\(accents)"/>
        """
}

func symbolSVG(_ path: CGPath, rings: [[CGPoint]], settings: Settings) throws -> String {
    let bounds = path.boundingBoxOfPath
    let regular = min(88 / bounds.height, 125 / bounds.width)
    let base = try fit(path, center: .zero, scale: regular)
    let weights = try variants(base, rings: rings, scale: regular, mode: settings.weights)
    let half = base.boundingBoxOfPath.width / 2
    guard 2 * half + settings.leftMargin + settings.rightMargin > 0 else {
        throw Problem("Margins leave no layout width.")
    }
    let primary = try primaryContours(rings, settings: settings)
    var guides = ""
    var shapes = ""
    for (size, baseline, ratio) in [("S", 696.0, 0.783), ("M", 1126.0, 1.0), ("L", 1556.0, 1.29)] {
        for (label, y) in [("Baseline", baseline), ("Capline", baseline - (size == "S" ? 70.459 : 70.46))] {
            guides += "<line id=\"\(label)-\(size)\" x1=\"263\" x2=\"3036\" y1=\"\(y)\" y2=\"\(y)\"/>\n"
        }
        if settings.weights == .variable && size != "S" { continue }
        for (weight, x, drawing) in weights {
            let id = weight + "-" + size
            let left = x - (half + settings.leftMargin) * ratio
            let right = x + (half + settings.rightMargin) * ratio
            let glyph = try fit(drawing, center: CGPoint(x: 0, y: -35.23), scale: ratio)
            for (side, pos) in [("left", left), ("right", right)] {
                guides +=
                    "<line id=\"\(side)-margin-\(id)\" x1=\"\(number(pos))\" x2=\"\(number(pos))\" y1=\"\(baseline-105)\" y2=\"\(baseline+35)\"/>\n"
            }
            shapes += """
                <g id="\(id)" transform="matrix(1 0 0 1 \(x) \(baseline))">
                \(try svgPaths(glyph, primary: primary, contourCount: rings.count))
                </g>\n
                """
        }
    }
    return """
        <svg xmlns="http://www.w3.org/2000/svg" width="3300" height="2200" viewBox="0 0 3300 2200">
        <g id="Notes">
        <rect id="artboard" fill="white" width="3300" height="2200" x="0" y="0"/>
        <text id="template-version" x="263" y="1933">Template v.\(settings.template).0</text>
        </g>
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

func comparison(_ mask: Mask) throws -> Data {
    let choices = [mask.selected] + mask.alternatives
    let w = mask.width
    let h = mask.height
    let images = try choices.map { choice in
        let rep = try bitmap(w, h) {}
        guard let bytes = rep.bitmapData else { throw Problem("Cannot draw ink comparison.") }
        for i in choice.pixels.indices {
            let value: UInt8 = choice.pixels[i] ? 0 : 255
            bytes[4 * i] = value
            bytes[4 * i + 1] = value
            bytes[4 * i + 2] = value
            bytes[4 * i + 3] = 255
        }
        return rep
    }
    let sheet = try bitmap(320 * choices.count, 356) {
        NSColor.white.setFill()
        CGRect(x: 0, y: 0, width: 320 * choices.count, height: 356).fill()
        let scale = 280 / CGFloat(max(w, h))
        for (index, choice) in choices.enumerated() {
            let x = CGFloat(320 * index + 160)
            let box = CGRect(x: 0, y: 0, width: CGFloat(w) * scale, height: CGFloat(h) * scale)
            images[index].draw(in: box.offsetBy(dx: x - box.midX, dy: 198 - box.midY))
            let title = "--ink \(choice.mode.rawValue)" + (index == 0 ? "  (auto)" : "")
            let style: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 19, weight: .medium), .foregroundColor: NSColor.black,
            ]
            let width = (title as NSString).size(withAttributes: style).width
            (title as NSString).draw(at: CGPoint(x: x - width / 2, y: 18), withAttributes: style)
        }
    }
    guard let png = sheet.representation(using: .png, properties: [:]) else {
        throw Problem("PNG encoding failed.")
    }
    return png
}

func build(_ options: Settings) throws {
    let fm = FileManager.default
    let out = options.destination
    guard !fm.fileExists(atPath: out.path) else { throw Problem("Output already exists. Choose a new directory.") }
    let mask = try Mask(loadImage(options.source), options)
    print("Ink: \(mask.selected.mode.rawValue) · threshold: \(mask.selected.threshold)")
    let rings = try trace(mask, settings: options)
    let path = try draw(rings)
    let png = try preview(path, mask: mask)
    let svg = try symbolSVG(path, rings: rings, settings: options)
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
    if !mask.alternatives.isEmpty {
        try comparison(mask).write(to: staging.appendingPathComponent("ink-options.png"))
        print(
            "Alpha can hide opaque details. Compare ink-options.png and rerun with the preferred --ink in a new directory."
        )
    }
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
