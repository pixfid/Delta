import SwiftUI

extension EnvironmentValues {
    /// Without the safe areas.
    @Entry var screenSize = CGSize(width: 390, height: 844)
}

extension View {
    /// Measures `screenSize` for everything inside.
    func providesScreenSize() -> some View { modifier(ScreenSizeReader()) }

    /// A width as a part of the screen's. Not `containerRelativeFrame`: beside
    /// flexible text in a scroll view it sent SwiftUI's layout round in circles
    /// (iOS 27), and the app hung.
    func shareOfScreen(_ share: Double) -> some View { modifier(ShareOfScreen(share: share)) }
}

private struct ScreenSizeReader: ViewModifier {
    @State private var size = CGSize(width: 390, height: 844)

    func body(content: Content) -> some View {
        content
            .environment(\.screenSize, size)
            .background { GeometryReader { proxy in Color.clear.onChange(of: proxy.size, initial: true) { size = $1 } } }
    }
}

private struct ShareOfScreen: ViewModifier {
    let share: Double
    @Environment(\.screenSize) private var screen

    func body(content: Content) -> some View { content.frame(width: screen.width * share) }
}
