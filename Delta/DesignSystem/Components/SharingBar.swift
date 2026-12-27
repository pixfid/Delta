import SwiftUI

/// A line about the file being prepared for sharing; a tap cancels it.
struct SharingBar: View {
    @Environment(LibrarySession.self) private var library

    var body: some View {
        if let song = library.sharing.song {
            Button { library.sharing.cancel() } label: {
                HStack(spacing: Space.m) {
                    Text("Preparing the file: \(song.title)").font(.detail).foregroundStyle(.ink).lineLimit(1)
                    Spacer(minLength: 0)
                    if let progress = library.sharing.progress { Text(verbatim: progress.text).font(.digits).foregroundStyle(.lamp) }
                    Image(systemName: "xmark").font(.caption.weight(.semibold)).foregroundStyle(.inkSoft)
                }
                .frame(maxWidth: .infinity, minHeight: Space.touch)
                .padding(.horizontal, Space.l)
            }
            .buttonStyle(KeyStyle())
            .accessibilityHint(Text("Cancels sharing"))
        }
    }
}

extension LibrarySession {
    /// Fetches the file first: the share sheet can neither show how far it is nor say why it failed.
    func share(_ song: Song) {
        sharing.start(song, then: Self.present) { self.playback.report($0) }
    }

    /// Over whatever is on screen by then, which may be a sheet.
    private static func present(_ file: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.compactMap(\.keyWindow).first?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        top.present(UIActivityViewController(activityItems: [file], applicationActivities: nil), animated: true)
    }
}
