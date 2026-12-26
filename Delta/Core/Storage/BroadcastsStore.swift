import Foundation
import Observation

/// Adds and removes the server's stations and podcasts. They are common to all its users,
/// so the server lets only administrators do it.
@MainActor @Observable
final class BroadcastsStore: ServerChanges {
    private(set) var mayEdit = false

    /// Asked once the lists are opened; without an answer the keys just don't appear.
    func checkRights() async {
        guard !mayEdit else { return }
        await read { self.mayEdit = try await $0.isAdministrator() }
    }

    func addStation(_ address: String, name: String) async -> Bool {
        guard let url = Self.url(address) else { return fail(APIError.invalidAddress) }
        let name = name.trimmingCharacters(in: .whitespaces)
        return await change(String(localized: "The station is added.")) { try await $0.addStation(url: url, name: name.isEmpty ? nil : name) }
    }

    func subscribe(_ address: String) async -> Bool {
        guard let url = Self.url(address) else { return fail(APIError.invalidAddress) }
        return await change(String(localized: "The podcast is added.")) {
            do { try await $0.addPodcast(url: url) } catch APIError.server(0, let message) {
                throw message.contains("already") ? PodcastRefused.known : .unreadable
            }
        }
    }

    func delete(_ station: Station) async -> Bool {
        await change(String(localized: "“\(station.name)” is deleted.")) { try await $0.deleteStation(id: station.id) }
    }

    func delete(_ podcast: Podcast) async -> Bool {
        await change(String(localized: "“\(podcast.title)” is deleted.")) { try await $0.deletePodcast(id: podcast.id) }
    }

    /// Links are pasted with or without their scheme.
    static func url(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: full), ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false else { return nil }
        return full
    }
}

enum PodcastRefused: LocalizedError {
    case known, unreadable
    var errorDescription: String? {
        switch self {
        case .known: String(localized: "This podcast is on the server already.")
        case .unreadable: String(localized: "The server couldn’t read this feed. The address of the RSS feed is needed, not of the site.")
        }
    }
}
