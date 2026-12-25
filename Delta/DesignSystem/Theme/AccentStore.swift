import Observation
import SwiftUI

/// The indicator colour of the player: taken from the cover that is playing.
@MainActor @Observable
final class AccentStore {
    private(set) var color: Color = .lamp
    @ObservationIgnored private let artwork: ArtworkCache

    init(artwork: ArtworkCache) { self.artwork = artwork }

    func follow(_ artworkID: String?) async {
        guard let artworkID, let image = try? await artwork.image(artworkID, size: 128).cgImage,
              let accent = await Accent.dominant(in: image) else {
            if !Task.isCancelled { color = .lamp }
            return
        }
        if !Task.isCancelled { color = Color(Accent.pair(for: accent)) }
    }
}

enum Accent {
    static func pair(for color: RGB) -> (light: RGB, dark: RGB) {
        (color.readable(on: [RGB.ground.light, RGB.plate.light]), color.readable(on: [RGB.ground.dark, RGB.plate.dark]))
    }

    /// The most present saturated hue; nil for a grey cover.
    static func dominant(in image: CGImage) async -> RGB? {
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }
        return dominant(in: stride(from: 0, to: pixels.count, by: 4).map {
            RGB(r: Double(pixels[$0]) / 255, g: Double(pixels[$0 + 1]) / 255, b: Double(pixels[$0 + 2]) / 255)
        })
    }

    static func dominant(in pixels: [RGB]) -> RGB? {
        var buckets = [(weight: Double, r: Double, g: Double, b: Double)](repeating: (0, 0, 0, 0), count: 18)
        for pixel in pixels {
            let (h, s, v) = pixel.hsv
            guard s > 0.28, v > 0.2 else { continue }
            // Squared: a small bright spot says more about a cover than a large murky ground.
            let weight = s * s * v * v
            let i = min(Int(h * 18), 17)
            buckets[i].weight += weight
            buckets[i].r += pixel.r * weight
            buckets[i].g += pixel.g * weight
            buckets[i].b += pixel.b * weight
        }
        guard let best = buckets.max(by: { $0.weight < $1.weight }), best.weight > Double(pixels.count) * 0.01 else { return nil }
        return RGB(r: best.r / best.weight, g: best.g / best.weight, b: best.b / best.weight)
    }
}
