// Draws the app icon: swift Tools/make-icon.swift Delta/Resources/Assets.xcassets/AppIcon.appiconset
import AppKit

func rgb(_ hex: UInt32) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func draw(ground: UInt32, ink: UInt32, soft: UInt32, lamp: UInt32, to path: String) {
    let context = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(rgb(ground))
    context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    context.setFillColor(rgb(ink))
    context.move(to: CGPoint(x: 312, y: 860))
    context.addLine(to: CGPoint(x: 772, y: 590))
    context.addLine(to: CGPoint(x: 312, y: 320))
    context.fillPath()
    for i in 0...16 { // the scale under it
        let x = 512 + CGFloat(i - 8) * 64
        context.setFillColor(rgb(i == 8 ? lamp : i < 8 ? ink : soft))
        let height: CGFloat = i == 8 ? 190 : i % 4 == 0 ? 120 : 70
        context.fill(CGRect(x: x - 9, y: 240 - height, width: 18, height: height))
    }
    let image = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}

let folder = CommandLine.arguments[1]
draw(ground: 0xDDE1E3, ink: 0x14191C, soft: 0x9AA4AA, lamp: 0x0A5C9E, to: folder + "/light.png")
draw(ground: 0x1A1E22, ink: 0xE8ECEE, soft: 0x59636A, lamp: 0x74C4F0, to: folder + "/dark.png")
