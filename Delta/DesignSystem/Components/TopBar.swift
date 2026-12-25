import SwiftUI

/// The flat bar on top of a page or a sheet. The system's own bar puts its
/// buttons on glass, which nothing else in this design has.
struct TopBar<Leading: View, Trailing: View>: View {
    var title: LocalizedStringKey?
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: Space.s) {
            // In stacks: an empty side still takes its half and keeps the title centred.
            HStack(spacing: 0) { leading }.frame(maxWidth: .infinity, alignment: .leading)
            if let title { Text(title).font(.label).foregroundStyle(.ink).lineLimit(1).layoutPriority(1).accessibilityAddTraits(.isHeader) }
            HStack(spacing: 0) { trailing }.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .buttonStyle(BarKeyStyle())
        .frame(minHeight: 52)
        .background(.ground)
    }
}

private struct BarKeyStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.row)
            .lineLimit(1)
            .foregroundStyle(.lamp)
            .padding(.horizontal, Space.l)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.5 : isEnabled ? 1 : 0.35)
    }
}

struct BackKey: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            Image(systemName: "arrow.left").font(.system(size: 20, weight: .medium)).foregroundStyle(.ink)
        }
        .accessibilityLabel("Back")
    }
}

extension View {
    /// The bar of a pushed page: the way back and, where the page has no heading, its title.
    func backBar(_ title: LocalizedStringKey? = nil) -> some View {
        topBar(title) { BackKey() } trailing: { EmptyView() }
    }

    func topBar(_ title: LocalizedStringKey?, @ViewBuilder leading: () -> some View = { EmptyView() },
                @ViewBuilder trailing: () -> some View) -> some View {
        let bar = TopBar(title: title, leading: leading, trailing: trailing)
        return safeAreaInset(edge: .top, spacing: 0) { bar }.toolbar(.hidden, for: .navigationBar)
    }
}

extension View {
    /// For the first page of a navigation stack. Without the system's bar UIKit
    /// turns the swipe back from the edge off; this turns it on again.
    func swipesBack() -> some View { background { SwipeBack().accessibilityHidden(true) } }
}

private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    /// Belongs to the first page, so it lives as long as the stack does.
    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            navigationController?.interactivePopGestureRecognizer?.delegate = self
        }

        /// On the first page there is nowhere to go, and a swipe begun there would freeze the stack.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let navigationController else { return false }
            return navigationController.viewControllers.count > 1 && navigationController.transitionCoordinator == nil
        }
    }
}
