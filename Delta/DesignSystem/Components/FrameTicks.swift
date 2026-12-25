import UIKit

/// Waits for the screen's next frames: by the second one, what was laid out before has been drawn.
@MainActor
final class FrameTicks: NSObject {
    private var left: Int
    private var done: CheckedContinuation<Void, Never>?

    static func wait(_ count: Int) async {
        let ticks = FrameTicks(count)
        await withCheckedContinuation { continuation in
            ticks.done = continuation
            // The link holds its target until it is invalidated.
            CADisplayLink(target: ticks, selector: #selector(tick)).add(to: .main, forMode: .common)
        }
    }

    private init(_ count: Int) { left = count }

    @objc private func tick(_ link: CADisplayLink) {
        left -= 1
        guard left <= 0 else { return }
        link.invalidate()
        done?.resume()
        done = nil
    }
}
