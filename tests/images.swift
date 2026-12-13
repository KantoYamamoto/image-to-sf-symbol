import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
func file(_ name: String) -> URL { root.appendingPathComponent(name) }

func fixture(_ name: String, paper: NSColor, ink: NSColor) throws {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 160, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 32)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    paper.setFill()
    CGRect(x: 0, y: 0, width: 240, height: 160).fill(using: .copy)
    ink.setFill()
    let ring = NSBezierPath(ovalIn: CGRect(x: 60, y: 20, width: 120, height: 120))
    ring.appendOval(in: CGRect(x: 80, y: 40, width: 80, height: 80))
    ring.windingRule = .evenOdd
    ring.fill()
    CGRect(x: 12, y: 125, width: 22, height: 22).fill()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: name.hasSuffix("png") ? .png : .jpeg, properties: [:])!.write(to: file(name))
}

func read(_ name: String) throws -> NSBitmapImageRep {
    try NSBitmapImageRep(data: Data(contentsOf: file(name)))!
}

if CommandLine.arguments[1] == "make" {
    try fixture("clear.png", paper: .clear, ink: .white)
    try fixture("light.jpg", paper: .black, ink: .white)
    try fixture("dark.jpg", paper: .white, ink: .black)
    try fixture("blank.png", paper: .white, ink: .white)
    let narrow = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
        <rect x="10" y="10" width="35" height="80"/><rect x="46" y="10" width="35" height="80"/>
        </svg>
        """
    try narrow.write(to: file("narrow.svg"), atomically: true, encoding: .utf8)
    let cutout = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
        <rect x="6" y="6" width="88" height="88"/>
        <rect x="10" y="10" width="80" height="80" fill="white"/>
        </svg>
        """
    try cutout.write(to: file("cutout.svg"), atomically: true, encoding: .utf8)
    let hairline = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
        <rect x="49.5" y="10" width="1" height="80"/>
        </svg>
        """
    try hairline.write(to: file("hairline.svg"), atomically: true, encoding: .utf8)
    let hole = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
        <path fill-rule="evenodd" d="M10 10H90V90H10Z M49 49V51H51V49Z"/>
        </svg>
        """
    try hole.write(to: file("hole.svg"), atomically: true, encoding: .utf8)
    let wide = narrow.replacingOccurrences(of: "x=\"46\"", with: "x=\"55\"")
    try wide.write(to: file("wide.svg"), atomically: true, encoding: .utf8)
} else {
    // A 15×13 source cannot divide 768 evenly. Every cell must still be a
    // solid 51×51 square, including the notch, highlight and one-cell tip.
    let grid = [
        "...............", "...###...###...", "..#####.#####..", ".##..#########.",
        ".##.##########.", ".#############.", "..###########..", "...#########...",
        "....#######....", ".....#####.....", "......###......", ".......#.......", "...............",
    ].map { Array($0) }
    let pixel = try read("pixel/preview.png")
    precondition(pixel.pixelsWide == 765 && pixel.pixelsHigh == 663)
    for y in 0..<pixel.pixelsHigh {
        for x in 0..<pixel.pixelsWide {
            let expected: CGFloat = grid[y / 51][x / 51] == "#" ? 0 : 1
            precondition(pixel.colorAt(x: x, y: y)!.redComponent == expected, "Pixel mismatch at \(x),\(y)")
        }
    }
    let options = try read("auto/ink-options.png")
    precondition(options.pixelsWide == 960)
    for (column, expected) in [[true, true], [false, true], [true, false]].enumerated() {
        let samples = [160, 42].map { options.colorAt(x: column * 320 + $0, y: 158)!.redComponent < 0.5 }
        precondition(samples == expected, "Wrong ink comparison in column \(column)")
    }
    let auto = try read("auto/preview.png")
    let frame = try read("frame/preview.png")
    precondition(auto.colorAt(x: 384, y: 384)!.redComponent < 0.5)
    precondition(frame.colorAt(x: 384, y: 384)!.redComponent > 0.5)
    for name in ["png", "jpeg", "dark"] {
        let rep = try read("\(name)/preview.png")
        func filled(_ x: Int, _ y: Int) -> Bool { rep.colorAt(x: x, y: y)!.redComponent < 0.5 }
        precondition(rep.pixelsWide == 768 && rep.pixelsHigh == 512)
        precondition(filled(72, 75) && !filled(72, 437), "Top-left detail changed orientation")
        precondition(!filled(384, 256) && filled(544, 256), "Ring or hole missing")
        precondition(!filled(1, 1), "Unexpected background")
    }
    let proof = try read("with spaces/proof.png")
    func ink(_ row: Int) -> Int {
        var count = 0
        for y in (row * 90)..<(row * 90 + 90) {
            for x in 880..<1060 {
                if proof.colorAt(x: x, y: y)!.redComponent < 0.5 { count += 1 }
            }
        }
        return count
    }
    let masses = [ink(0), ink(1), ink(2)]
    precondition(masses[0] > 0 && masses[0] < masses[1] && masses[1] < masses[2], "Weight order: \(masses)")

    let variable = try read("variable/proof.png")
    let chart = try read("variable/alignment.png")
    precondition(chart.pixelsHigh == 1120 && variable.pixelsHigh == 1620)
    var previous = 0
    for row in 0..<9 {
        var main = 0
        var accent = 0
        for y in (row * 90)..<(row * 90 + 90) {
            for x in 880..<1060 {
                let color = variable.colorAt(x: x, y: y)!
                if color.redComponent < 0.5 { main += 1 }
                if color.redComponent - color.blueComponent > 0.4 { accent += 1 }
            }
        }
        precondition(main > previous && accent > 0, "Missing interpolation or palette at row \(row)")
        previous = main
    }
    // The compiler can accept an incomplete template and substitute a single
    // weight. Compare the exported commands as well as the rendered pixels.
    let document = try XMLDocument(
        contentsOf: file("variable/Assets.xcassets/custom.variable.symbolset/custom.variable.svg"))
    var commands = [[String]]()
    for weight in ["Ultralight", "Regular", "Black"] {
        let nodes = try document.nodes(forXPath: "//*[@id='\(weight)-S']/*[local-name()='path']")
        precondition(nodes.count == 2)
        commands.append(
            nodes.map { node in
                let data = (node as! XMLElement).attribute(forName: "d")!.stringValue!
                return data.filter { $0.isLetter }
            })
    }
    precondition(commands[0] == commands[1] && commands[1] == commands[2])
}
