import SwiftUI

/// A square cover. Loads only the pixels it shows and stops when it leaves the screen.
struct Artwork: View {
    let id: String?
    /// Expected side in points: picks the thumbnail.
    let side: CGFloat
    /// Moves the picture inside its frame.
    var shift: CGFloat = 0

    @Environment(LibrarySession.self) private var library
    @Environment(\.displayScale) private var scale
    @State private var loaded: (key: String, image: UIImage)?

    var body: some View {
        let size = ArtworkCache.size(for: side * scale)
        let key = "\(id ?? "")_\(size)"
        Color.plate
            .overlay {
                Group {
                    if let image = loaded?.key == key ? loaded?.image : id.flatMap({ library.artwork.cached($0, size: size) }) {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else {
                        DeltaMark().fill(.rule).frame(width: side * 0.2, height: side * 0.24)
                    }
                }
                .offset(y: shift)
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityHidden(true)
            .task(id: key) {
                guard let id, loaded?.key != key else { return }
                if let image = try? await library.artwork.image(id, size: size), !Task.isCancelled { loaded = (key, image) }
            }
    }
}
