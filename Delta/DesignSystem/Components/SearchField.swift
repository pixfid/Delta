import SwiftUI

struct SearchField: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    var submit: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "magnifyingglass").foregroundStyle(.inkSoft).accessibilityHidden(true)
            TextField(prompt, text: $text)
                .font(.row)
                .focused($isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .onSubmit(submit)
                .accessibilityLabel("Search")
            if !text.isEmpty {
                Button { text = ""; isFocused = true } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(.inkSoft)
                        .frame(width: Space.touch, height: Space.touch)
                }
                .accessibilityLabel("Clear")
            }
        }
        .padding(.leading, Space.l)
        .padding(.trailing, Space.xs)
        .frame(minHeight: 56)
        .background(.plate)
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
    }
}
