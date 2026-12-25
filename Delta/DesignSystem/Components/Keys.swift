import SwiftUI

/// A flat key of the deck: pressing darkens the plate, nothing moves.
struct KeyStyle: ButtonStyle {
    enum Kind { case plate, solid, bare }
    var kind: Kind = .plate
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(kind == .solid ? Color.ground : .ink)
            .background {
                switch kind {
                case .plate: Color.plate
                case .solid: Color.ink
                case .bare: Color.clear
                }
            }
            .overlay { Color.ink.opacity(configuration.isPressed ? (kind == .solid ? 0 : 0.12) : 0) }
            .opacity(configuration.isPressed && kind == .solid ? 0.75 : isEnabled ? 1 : 0.35)
            .contentShape(Rectangle())
            .animation(.key, value: configuration.isPressed)
    }
}

/// "Play" and "Shuffle" above every list of songs.
struct PlayKeys: View {
    var isBusy = false
    let play: () -> Void
    let shuffle: () -> Void

    var body: some View {
        HStack(spacing: 1) {
            Button(action: play) { label("Play", "play.fill") }.buttonStyle(KeyStyle(kind: .solid))
            Button(action: shuffle) { label("Shuffle", "shuffle") }.buttonStyle(KeyStyle())
        }
        .disabled(isBusy)
    }

    private func label(_ title: LocalizedStringKey, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .font(.label)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, Space.s)
            .frame(maxWidth: .infinity, minHeight: 52)
    }
}

/// An icon that is on or off: colour plus a tick under it, never colour alone.
struct ToggleKey: View {
    let icon: String
    let title: LocalizedStringKey
    let isOn: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 19, weight: .medium)).frame(height: 24)
                Rectangle().frame(width: 14, height: 2).opacity(isOn ? 1 : 0)
            }
            .foregroundStyle(isOn ? tint : .inkSoft)
            .frame(maxWidth: .infinity, minHeight: 52)
        }
        .buttonStyle(KeyStyle(kind: .bare))
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A row of words, one of them chosen.
struct WordPicker<Value: Hashable>: View {
    let values: [Value]
    @Binding var selection: Value
    let title: (Value) -> LocalizedStringKey
    @Namespace private var mark

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.l) {
                    ForEach(values, id: \.self) { value in
                        let isOn = value == selection
                        Button { selection = value } label: {
                            Text(title(value))
                                .font(.system(.title3, weight: .semibold).width(.expanded))
                                .foregroundStyle(isOn ? Color.ink : .inkSoft.opacity(0.75))
                                .frame(minHeight: Space.touch)
                                .overlay(alignment: .bottomLeading) {
                                    if isOn { Rectangle().fill(.lamp).frame(width: 14, height: 2).matchedGeometryEffect(id: 0, in: mark) }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isOn ? .isSelected : [])
                        .id(value)
                    }
                }
                .padding(.horizontal, Space.l)
                .animation(.panel, value: selection)
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
            .onChange(of: selection) { withAnimation(.panel) { proxy.scrollTo(selection, anchor: .center) } }
        }
    }
}
