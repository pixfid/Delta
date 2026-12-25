import SwiftUI

/// Geometry of the tape: how long a second is, and where the marks go.
struct ScaleMetrics: Equatable {
    let pointsPerSecond: Double
    let minor: Double
    let major: Double

    /// The tape is two to four screens long: finer than a slider, yet never endless.
    init(duration: Double, width: Double) {
        let duration = max(duration, 1), width = max(width, 1)
        pointsPerSecond = max(2 * width / duration, min(4 * width / duration, 1.5))
        let steps: [Double] = [1, 2, 5, 10, 15, 30, 60, 120, 300, 600, 1800, 3600]
        let scale = pointsPerSecond
        minor = steps.first { $0 * scale >= 7 } ?? 3600
        let minor = minor
        major = steps.first { $0 * scale >= 72 && $0.truncatingRemainder(dividingBy: minor) == 0 } ?? minor * 10
    }
}

/// The signature control: a tuner scale. The needle stands still, the tape
/// with the song's time runs under it; dragging the tape seeks.
struct Scale: View {
    let clock: PlaybackClock
    let tint: Color
    /// A broadcast: the tape has no end and can't be moved.
    var isLive = false
    /// Position under the needle while dragging; nil otherwise.
    @Binding var scrub: Double?
    let seek: (Double) -> Void

    @State private var dragStart: Double?
    @ScaledMetric(relativeTo: .caption) private var labelSize = 11.0

    var body: some View {
        GeometryReader { proxy in
            let metrics = ScaleMetrics(duration: isLive ? 240 : clock.duration, width: proxy.size.width)
            Tape(position: scrub ?? clock.position, duration: isLive ? .infinity : clock.duration, metrics: metrics, labelSize: min(labelSize, 18), tint: tint)
                .contentShape(Rectangle())
                .gesture(drag(metrics))
                .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                    release(at: clock.position + (tap.location.x - proxy.size.width / 2) / metrics.pointsPerSecond)
                })
                .sensoryFeedback(.selection, trigger: scrub.map { Int($0 / metrics.major) }) { $0 != nil && $1 != nil && $0 != $1 }
        }
        .frame(height: 76)
        .allowsHitTesting(!isLive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Position")
        .accessibilityValue(Text("\(TimeText.spoken(clock.position)) of \(TimeText.spoken(clock.duration))"))
        .accessibilityAdjustableAction { direction in
            let step = max(clock.duration / 20, 5)
            seek(clamp(clock.position + (direction == .increment ? step : -step)))
        }
        .accessibilityHidden(isLive)
    }

    private func drag(_ metrics: ScaleMetrics) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                let start = dragStart ?? clock.position
                dragStart = start
                scrub = clamp(start - value.translation.width / metrics.pointsPerSecond)
            }
            .onEnded { value in
                let start = dragStart ?? clock.position
                dragStart = nil
                release(at: start - value.predictedEndTranslation.width / metrics.pointsPerSecond)
            }
    }

    private func release(at position: Double) {
        guard clock.duration > 0 else { return }
        let target = clamp(position)
        if scrub == nil { scrub = clock.position }
        withAnimation(.panel) { scrub = target } completion: {
            if dragStart == nil { scrub = nil }
        }
        seek(target)
    }

    private func clamp(_ position: Double) -> Double { min(max(position, 0), max(clock.duration - 0.5, 0)) }
}

private struct Tape: View, @MainActor Animatable {
    var position: Double
    let duration: Double
    let metrics: ScaleMetrics
    let labelSize: Double
    let tint: Color

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let centre = size.width / 2
            let half = centre / metrics.pointsPerSecond
            let first = max((position - half) / metrics.minor, 0).rounded(.down)
            let last = min((position + half) / metrics.minor, duration / metrics.minor).rounded(.down)
            var played = Path(), ahead = Path()
            for step in stride(from: first, through: max(first, last), by: 1) {
                let time = step * metrics.minor
                let x = centre + (time - position) * metrics.pointsPerSecond
                let isMajor = time.truncatingRemainder(dividingBy: metrics.major) == 0
                let mark = CGRect(x: x - 0.75, y: 14, width: 1.5, height: isMajor ? 28 : 15)
                if time <= position { played.addRect(mark) } else { ahead.addRect(mark) }
                if isMajor {
                    let text = Text(TimeText.clock(time)).font(.system(size: labelSize).monospacedDigit()).foregroundStyle(.inkSoft)
                    context.draw(text, at: CGPoint(x: x, y: 46), anchor: .top)
                }
            }
            context.fill(played, with: .color(.ink))
            context.fill(ahead, with: .color(.inkSoft.opacity(0.55)))
            // The end of the song: a wall on the tape.
            let end = centre + (duration - position) * metrics.pointsPerSecond
            if end < size.width { context.fill(Path(CGRect(x: end, y: 14, width: 3, height: 28)), with: .color(.ink)) }

            var needle = Path(CGRect(x: centre - 1, y: 6, width: 2, height: 38))
            needle.move(to: CGPoint(x: centre - 7, y: 0))
            needle.addLine(to: CGPoint(x: centre + 7, y: 0))
            needle.addLine(to: CGPoint(x: centre, y: 11))
            needle.closeSubpath()
            context.fill(needle, with: .color(tint))
        }
    }
}

/// The same scale at rest: the whole song across the top edge of the deck.
struct ScaleSeam: View {
    let clock: PlaybackClock
    let tint: Color

    var body: some View {
        let progress = clock.progress
        Canvas { context, size in
            let count = Int(size.width / 6)
            var played = Path(), ahead = Path()
            for i in 0...count {
                let x = Double(i) / Double(count) * size.width
                let mark = CGRect(x: x - 0.5, y: 0, width: 1, height: i % 10 == 0 ? 8 : 5)
                if Double(i) / Double(count) <= progress { played.addRect(mark) } else { ahead.addRect(mark) }
            }
            context.fill(ahead, with: .color(.rule))
            context.fill(played, with: .color(tint))
            context.fill(Path(CGRect(x: progress * (size.width - 2), y: 0, width: 2, height: 10)), with: .color(tint))
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
