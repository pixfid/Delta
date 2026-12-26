import SwiftUI

struct StationsList: View {
    @Environment(LibrarySession.self) private var library

    var body: some View {
        Loadable(id: library.broadcasts.revision) { try await library.repository.stations() } content: { stations in
            List {
                if library.broadcasts.mayEdit { AddBroadcastKey(kind: .station).plainRow() }
                if stations.isEmpty {
                    EmptyState(title: "No stations yet", message: "Stations added on the server appear here.").plainRow()
                }
                ForEach(Array(stations.enumerated()), id: \.element.id) { index, station in
                    // The other stations stand in the queue: next and previous switch between them.
                    let isCurrent = library.playback.current?.song.id == station.song.id
                    EntryRow(artworkID: station.artworkID, title: station.name,
                             detail: isCurrent ? library.playback.onAir ?? detail(station) : detail(station), isCurrent: isCurrent) {
                        library.playback.playOrToggle(stations.map(\.song), startAt: index)
                    }
                    .contextMenu {
                        if library.broadcasts.mayEdit { DeleteForEveryone(name: station.name) { await library.broadcasts.delete(station) } }
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
        .task { await library.broadcasts.checkRights() }
    }

    private func detail(_ station: Station) -> String {
        [station.genre, station.bitRate.map { String(localized: "\($0) kbps") }].compactMap(\.self).joined(separator: " · ")
    }
}

struct PodcastsList: View {
    @Environment(LibrarySession.self) private var library
    @Environment(Router.self) private var router

    var body: some View {
        Loadable(id: library.broadcasts.revision) { try await library.repository.podcasts() } content: { podcasts in
            List {
                if library.broadcasts.mayEdit { AddBroadcastKey(kind: .podcast).plainRow() }
                if podcasts.isEmpty {
                    EmptyState(title: "No podcasts yet", message: "Podcasts added on the server appear here.").plainRow()
                }
                ForEach(podcasts) { podcast in
                    EntryRow(artworkID: podcast.artworkID, title: podcast.title, detail: podcast.about ?? "") {
                        router.open(.podcast(podcast.id))
                    }
                    .contextMenu {
                        if library.broadcasts.mayEdit { DeleteForEveryone(name: podcast.title) { await library.broadcasts.delete(podcast) } }
                    }
                    .plainRow()
                }
            }
            .plainList()
        }
        .task { await library.broadcasts.checkRights() }
    }
}

/// A menu within the menu: one touch by mistake deletes nothing.
private struct DeleteForEveryone: View {
    let name: String
    let delete: () async -> Bool

    var body: some View {
        Menu("Delete from the server", systemImage: "trash") {
            Button("Delete “\(name)” for everyone", role: .destructive) { Task { _ = await delete() } }
        }
    }
}

/// A key that turns into fields for the address and, for a station, its name.
struct AddBroadcastKey: View {
    enum Kind { case station, podcast }
    let kind: Kind
    @Environment(LibrarySession.self) private var library
    @State private var isOpen = false
    @State private var address = ""
    @State private var name = ""
    @State private var isSending = false
    @FocusState private var isFocused: Bool

    var body: some View {
        if isOpen {
            VStack(alignment: .leading, spacing: 0) {
                TextField(kind == .station ? "Address of the stream" : "Address of the RSS feed", text: $address)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($isFocused).submitLabel(kind == .station ? .next : .done)
                    .onSubmit { if kind == .podcast { add() } }
                    .frame(minHeight: 56)
                if kind == .station {
                    TextField("Name, or empty to take the station’s own", text: $name).submitLabel(.done).onSubmit(add).frame(minHeight: 56)
                }
                HStack(spacing: Space.l) {
                    let isReady = !isSending && !address.allSatisfy(\.isWhitespace)
                    Button("Add", action: add).foregroundStyle(isReady ? Color.lamp : .inkSoft).disabled(!isReady)
                    Button("Cancel", action: close).foregroundStyle(.inkSoft)
                    if isSending { ProgressView().tint(.inkSoft) }
                }
                .font(.label)
                .buttonStyle(.borderless) // two buttons in one row, each on its own
                .frame(minHeight: 52)
            }
            .font(.row)
            .padding(.horizontal, Space.l)
            .background(.plate)
            .onAppear { isFocused = true }
        } else {
            Button { isOpen = true } label: {
                Label(kind == .station ? "Add a station" : "Add a podcast", systemImage: "plus").font(.label).foregroundStyle(.lamp)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.horizontal, Space.l)
            }
            .buttonStyle(KeyStyle(kind: .bare))
        }
    }

    private func add() {
        guard !isSending, !address.allSatisfy(\.isWhitespace) else { return }
        isSending = true
        Task {
            // A failure keeps the address for another try.
            let isAdded = switch kind {
            case .station: await library.broadcasts.addStation(address, name: name)
            case .podcast: await library.broadcasts.subscribe(address)
            }
            if isAdded { close() }
            isSending = false
        }
    }

    private func close() {
        isFocused = false
        address = ""
        name = ""
        isOpen = false
    }
}

#if DEBUG
#Preview("Radio") { PreviewLibrary { StationsList() } }
#Preview("Podcasts") { PreviewLibrary { PodcastsList() } }
#endif
