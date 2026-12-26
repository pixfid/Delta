import SwiftUI
import Testing
import UIKit
@testable import Delta

/// Leaving a section of the library and coming back must not lose the place in it.
@MainActor struct LibraryPagesTests {
    @Test(arguments: [LibraryCategory.albums, .songs])
    func sectionKeepsItsPlace(_ category: LibraryCategory) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let repository = FakeRepository()
        repository.albums = (0..<60).map {
            Album(id: "\($0)", name: "Album \($0)", artist: "Artist", artistID: nil, artworkID: nil, songCount: 1, duration: 1, year: 2026, isStarred: false)
        }
        let app = AppModel.preview()
        let library = LibrarySession(account: "test", repository: repository, engine: FakeEngine(), settings: app.settings, reachability: app.reachability,
                                     store: LocalStore(directory: temporaryDirectory()),
                                     transport: DownloadTransport(directory: temporaryDirectory(), configuration: .ephemeral))
        let router = Router()
        router.libraryCategory = category
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: LibraryView().providesScreenSize()
            .environment(app).environment(app.settings).environment(library).environment(router))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        try await Task.sleep(for: .seconds(1))
        let list = try #require(shownList(in: window))
        list.setContentOffset(CGPoint(x: 0, y: 500), animated: false)
        try await Task.sleep(for: .milliseconds(300))
        router.libraryCategory = .favorites
        try await Task.sleep(for: .seconds(1))
        router.libraryCategory = category
        try await Task.sleep(for: .seconds(1))
        let back = try #require(shownList(in: window))
        #expect(abs(back.contentOffset.y - 500) < 1)
    }

    /// The vertical list in the middle of the window.
    private func shownList(in window: UIWindow) -> UICollectionView? {
        func lists(_ view: UIView) -> [UICollectionView] {
            view.subviews.flatMap { ($0 as? UICollectionView).map { [$0] } ?? [] + lists($0) } + view.subviews.flatMap(lists)
        }
        return lists(window).first {
            let frame = $0.convert($0.bounds, to: window)
            return abs(frame.minX) < 1 && $0.contentSize.height > $0.bounds.height && $0.contentSize.width <= window.bounds.width + 1
        }
    }
}
