import Observation

enum Section: CaseIterable, Hashable { case home, library, search }

enum Route: Hashable {
    case album(String)
    case artist(String)
    case playlist(String)
    case podcast(String)
    /// For when the section itself is hidden from the library.
    case favorites, downloads
}

enum LibraryCategory: String, CaseIterable, Hashable { case albums, artists, songs, playlists, favorites, radio, podcasts, downloads }

@MainActor @Observable
final class Router {
    private(set) var section: Section = .home
    /// Sections opened so far: the others aren't built until needed.
    private(set) var visited: Set<Section> = [.home]
    var paths: [Section: [Route]] = [:]
    var libraryCategory: LibraryCategory = .albums
    var isPlayerOpen = false
    /// The song a playlist is being chosen for.
    var songForPlaylist: Song?

    /// Choosing the section you are in returns to its first screen.
    func select(_ new: Section) {
        if new == section { paths[new] = [] }
        visited.insert(new)
        section = new
    }

    func open(_ route: Route) {
        isPlayerOpen = false
        guard paths[section]?.last != route else { return }
        paths[section, default: []].append(route)
    }

    /// - Parameter isListed: a section hidden from the library opens as a page of its own.
    func show(_ category: LibraryCategory, isListed: Bool) {
        guard isListed else { return open(category == .downloads ? .downloads : .favorites) }
        isPlayerOpen = false
        libraryCategory = category
        paths[.library] = []
        visited.insert(.library)
        section = .library
    }
}
