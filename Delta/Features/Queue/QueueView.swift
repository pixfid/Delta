import SwiftUI

struct QueueView: View {
    @Environment(LibrarySession.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var moves = 0

    var body: some View {
        let playback = library.playback
        let upcoming = Array(playback.queue.upcoming)
        List {
            if let current = playback.current {
                title("Now playing")
                row(current, isCurrent: true).plainRow()
            }
            title("Up next")
            if upcoming.isEmpty {
                Text("The queue ends here. Hold any song to add it.").font(.detail).foregroundStyle(.inkSoft)
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).plainRow()
            }
            ForEach(upcoming) { item in
                Button { playback.jump(to: item.id) } label: { row(item, isCurrent: false) }
                    .buttonStyle(KeyStyle(kind: .bare))
                    .plainRow()
                    .accessibilityAction(named: "Remove from queue") { playback.remove(item.id) }
            }
            .onMove { source, destination in
                playback.moveUpcoming(from: source, to: destination)
                moves += 1
            }
            .onDelete { offsets in
                for id in offsets.map({ upcoming[$0].id }) { playback.remove(id) }
            }
        }
        .plainList()
        .sensoryFeedback(.impact(weight: .light), trigger: moves)
        .topBar("Queue") {
            Button("Clear") { playback.clearUpcoming() }.disabled(upcoming.isEmpty)
        } trailing: { Button("Done") { dismiss() } }
        .presentationDetents([.medium, .large])
        .presentationCornerRadius(0)
        .presentationBackground(.ground)
    }

    private func title(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.label).foregroundStyle(.inkSoft)
            .padding(.horizontal, Space.l).padding(.top, Space.m).padding(.bottom, Space.xs)
            .plainRow()
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ item: QueueItem, isCurrent: Bool) -> some View {
        HStack(spacing: Space.m) {
            Artwork(id: item.song.artworkID, side: 44).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.song.title).font(.row).foregroundStyle(isCurrent ? Color.lamp : .ink)
                Text(item.song.artist ?? "").font(.detail).foregroundStyle(.inkSoft)
            }
            .lineLimit(1)
            Spacer(minLength: Space.s)
            if item.song.duration > 0 { Text(TimeText.clock(Double(item.song.duration))).font(.digits).foregroundStyle(.inkSoft) }
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
#Preview("Queue") { PreviewLibrary { QueueView() } }
#endif
