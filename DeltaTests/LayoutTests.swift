import SwiftUI
import Testing
import UIKit
@testable import Delta

/// The home screen once sent SwiftUI's layout into an endless loop when a song
/// appeared on it: at launch, and behind an album when a song was tapped.
@MainActor struct LayoutTests {
    @Test(arguments: [("Твой папа был прав", "Алексей Фалько & Ансамбль музыкантов"),
                      ("In The Air Tonight", "Phil Collins"),
                      ("Живой концерт, который не помещается в одну строку", "Ансамбль")])
    func homeSettlesWhenASongAppears(title: String, artist: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let repository = FakeRepository()
        repository.albums = (0..<7).map { i in
            Album(id: "\(i)", name: String(repeating: "Ничего не бойся, я с тобой ", count: i % 3 + 1), artist: i % 2 == 0 ? artist : "BarDak",
                  artistID: nil, artworkID: nil, songCount: 1, duration: 1, year: 2026, isStarred: false)
        }
        let app = AppModel.preview()
        let library = LibrarySession(account: "test", repository: repository, engine: FakeEngine(), settings: app.settings, reachability: app.reachability,
                                     store: LocalStore(directory: temporaryDirectory()),
                                     transport: DownloadTransport(directory: temporaryDirectory(), configuration: .ephemeral))
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIHostingController(rootView: ShellView()
            .environment(app).environment(app.settings).environment(library))
        defer { window.isHidden = true }

        // A loop never gives the main thread back, so only another thread can fail the test.
        let watchdog = DispatchWorkItem { fatalError("the home screen's layout doesn't end: \(title)") }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: watchdog)
        defer { watchdog.cancel() }

        window.makeKeyAndVisible()
        for position in 0..<3 {
            try await Task.sleep(for: .milliseconds(150))
            library.playback.play([song("\(position)", title: position == 1 ? "BarDak" : title, artist: artist)])
        }
        try await Task.sleep(for: .milliseconds(150))
        #expect(library.playback.current?.song.id == "2")
    }
}
