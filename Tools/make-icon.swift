// Draws the app icons and their pictures for the settings: swift Tools/make-icon.swift Delta/Resources/Assets.xcassets
import AppKit

typealias Polygon = [CGPoint]

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// An equilateral triangle filling the icon's middle, its first corner at `angle`: 0 plays, 90 is a Δ.
func triangle(radius: CGFloat, angle: CGFloat) -> Polygon {
    let turn = angle * .pi / 180
    let center = CGPoint(x: 512 - radius / 4 * cos(turn), y: 512 - radius / 4 * sin(turn))
    return (0..<3).map { i in
        let a = turn + CGFloat(i) * 2 * .pi / 3
        return CGPoint(x: center.x + radius * cos(a), y: center.y + radius * sin(a))
    }
}

/// Where the lines `a`–`b` and `c`–`d` meet.
func crossing(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGPoint {
    let r = CGPoint(x: b.x - a.x, y: b.y - a.y), s = CGPoint(x: d.x - c.x, y: d.y - c.y)
    let t = ((c.x - a.x) * s.y - (c.y - a.y) * s.x) / (r.x * s.y - r.y * s.x)
    return CGPoint(x: a.x + r.x * t, y: a.y + r.y * t)
}

/// A convex counter-clockwise polygon with every side moved inwards.
func inset(_ polygon: Polygon, by distance: CGFloat) -> Polygon {
    let sides = polygon.indices.map { i -> (CGPoint, CGPoint) in
        let a = polygon[i], b = polygon[(i + 1) % polygon.count], length = hypot(b.x - a.x, b.y - a.y)
        let x = -(b.y - a.y) / length * distance, y = (b.x - a.x) / length * distance
        return (CGPoint(x: a.x + x, y: a.y + y), CGPoint(x: b.x + x, y: b.y + y))
    }
    return sides.indices.map { i in
        let before = sides[(i + sides.count - 1) % sides.count]
        return crossing(before.0, before.1, sides[i].0, sides[i].1)
    }
}

func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }

extension CGContext {
    func fill(_ polygons: Polygon..., color: UInt32) {
        setFillColor(rgb(color))
        for polygon in polygons { addLines(between: polygon); closePath() }
        fillPath(using: .evenOdd) // a second polygon is a hole in the first
    }
}

/// The colours of one icon in one appearance.
struct Paint { let ground, ink, soft, lamp: UInt32 }

/// The tuner's scale under a play key.
func scale(_ context: CGContext, _ paint: Paint) {
    context.fill([CGPoint(x: 312, y: 860), CGPoint(x: 772, y: 590), CGPoint(x: 312, y: 320)], color: paint.ink)
    for i in 0...16 {
        let x = 512 + CGFloat(i - 8) * 64
        context.setFillColor(rgb(i == 8 ? paint.lamp : i < 8 ? paint.ink : paint.soft))
        let height: CGFloat = i == 8 ? 190 : i % 4 == 0 ? 120 : 70
        context.fill(CGRect(x: x - 9, y: 240 - height, width: 18, height: height))
    }
}

/// Sound leaving a small play key, wave after wave.
func waves(_ context: CGContext, _ paint: Paint) {
    let outer = triangle(radius: 410, angle: 0), root = middle(outer[1], outer[2])
    func scaled(_ s: CGFloat) -> Polygon { outer.map { CGPoint(x: root.x + ($0.x - root.x) * s, y: root.y + ($0.y - root.y) * s) } }
    context.fill(scaled(1), scaled(0.83), color: paint.soft)
    context.fill(scaled(0.74), scaled(0.57), color: paint.lamp)
    context.fill(scaled(0.48), color: paint.ink)
}

/// A Δ of three plates, the top one lit.
func facets(_ context: CGContext, _ paint: Paint) {
    let outer = triangle(radius: 430, angle: 90)
    let center = CGPoint(x: outer.map(\.x).reduce(0, +) / 3, y: outer.map(\.y).reduce(0, +) / 3)
    for i in 0..<3 {
        let plate = inset([outer[i], middle(outer[i], outer[(i + 1) % 3]), center, middle(outer[(i + 2) % 3], outer[i])], by: 17)
        if i == 0 { context.fill(plate, color: paint.lamp) } else { context.fill(plate, inset(plate, by: 46), color: paint.ink) }
    }
}

/// Three bars chasing each other round a play key.
func twist(_ context: CGContext, _ paint: Paint) {
    let outer = triangle(radius: 430, angle: 0), hole = inset(outer, by: 128)
    let colors = [paint.ink, paint.soft, paint.lamp]
    /// Where the hole's side, going on past its corner `i`, comes out.
    func exit(_ i: Int) -> CGPoint { crossing(hole[(i + 2) % 3], hole[i % 3], outer[i % 3], outer[(i + 1) % 3]) }
    for i in 0..<3 { context.fill(inset([exit(i), outer[(i + 1) % 3], exit(i + 1), hole[i]], by: 11), color: colors[i]) }
}

/// Two play keys linked: one passes over above, the other below.
func duo(_ context: CGContext, _ paint: Paint) {
    let shape = triangle(radius: 330, angle: 0)
    func moved(_ x: CGFloat) -> Polygon { shape.map { CGPoint(x: $0.x + x, y: $0.y) } }
    func outline(_ polygon: Polygon, color: UInt32) {
        context.fill(inset(polygon, by: -20), inset(polygon, by: 66), color: paint.ground)
        context.fill(polygon, inset(polygon, by: 46), color: color)
    }
    let left = moved(-105), right = moved(105)
    outline(left, color: paint.ink)
    // The left one's upper side and its margins stay clear of the right one.
    let above = inset(left, by: -20), below = inset(left, by: 66)
    context.addRect(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.addLines(between: [above[0], above[1], below[1], below[0]])
    context.closePath()
    context.clip(using: .evenOdd)
    outline(right, color: paint.lamp)
}

/// A bare Δ standing on a lit line.
func outline(_ context: CGContext, _ paint: Paint) {
    let outer = triangle(radius: 420, angle: 90), inner = inset(outer, by: 58)
    context.fill(outer, inner, color: paint.ink)
    context.fill([outer[1], outer[2], inner[2], inner[1]], color: paint.lamp)
}

let icons: [(name: String, draw: (CGContext, Paint) -> Void, light: Paint, dark: Paint)] = [
    ("Scale", scale, Paint(ground: 0xDDE1E3, ink: 0x14191C, soft: 0x9AA4AA, lamp: 0x0A5C9E),
     Paint(ground: 0x1A1E22, ink: 0xE8ECEE, soft: 0x59636A, lamp: 0x74C4F0)),
    ("Waves", waves, Paint(ground: 0x2A1D12, ink: 0xFFE04A, soft: 0xF5822A, lamp: 0xFBB034),
     Paint(ground: 0x15100B, ink: 0xFFE04A, soft: 0xE0701C, lamp: 0xF2A122)),
    ("Facets", facets, Paint(ground: 0xF1F3F4, ink: 0x24292D, soft: 0x24292D, lamp: 0xC8402F),
     Paint(ground: 0x1A1E22, ink: 0xE8ECEE, soft: 0xE8ECEE, lamp: 0xFF7A66)),
    ("Twist", twist, Paint(ground: 0x2B3035, ink: 0xFFFFFF, soft: 0xB4BCC0, lamp: 0x7F8A91),
     Paint(ground: 0x101315, ink: 0xF1F3F4, soft: 0xA3AEB5, lamp: 0x6B767D)),
    ("Duo", duo, Paint(ground: 0xDDE1E3, ink: 0x14191C, soft: 0x14191C, lamp: 0x0B7A6F),
     Paint(ground: 0x1A1E22, ink: 0xE8ECEE, soft: 0xE8ECEE, lamp: 0x4FD0BF)),
    ("Outline", outline, Paint(ground: 0x0A5C9E, ink: 0xFFFFFF, soft: 0xFFFFFF, lamp: 0x9BD6F6),
     Paint(ground: 0x0C1E2E, ink: 0xE8ECEE, soft: 0xE8ECEE, lamp: 0x74C4F0)),
]

func render(_ draw: (CGContext, Paint) -> Void, _ paint: Paint, side: Int, to path: String) {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.scaleBy(x: CGFloat(side) / 1024, y: CGFloat(side) / 1024)
    context.setFillColor(rgb(paint.ground))
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    draw(context, paint)
    let image = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

func write(_ set: String, side: Int, entry: [String: String], _ icon: (name: String, draw: (CGContext, Paint) -> Void, light: Paint, dark: Paint)) {
    let folder = CommandLine.arguments[1] + "/" + set
    try! FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    render(icon.draw, icon.light, side: side, to: folder + "/light.png")
    render(icon.draw, icon.dark, side: side, to: folder + "/dark.png")
    var light: [String: Any] = entry, dark: [String: Any] = entry
    light["filename"] = "light.png"
    dark["filename"] = "dark.png"
    dark["appearances"] = [["appearance": "luminosity", "value": "dark"]]
    let contents: [String: Any] = ["images": [light, dark], "info": ["author": "xcode", "version": 1]]
    try! JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys]).write(to: URL(fileURLWithPath: folder + "/Contents.json"))
}

for icon in icons {
    write(icon.name == "Scale" ? "AppIcon.appiconset" : "Icon\(icon.name).appiconset", side: 1024,
          entry: ["idiom": "universal", "platform": "ios", "size": "1024x1024"], icon)
    // An app can't show its own icon sets, so the settings have pictures.
    write("Preview\(icon.name).imageset", side: 240, entry: ["idiom": "universal", "scale": "3x"], icon)
}
