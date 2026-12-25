import Foundation
import Testing
@testable import Delta

@MainActor struct HistoryTests {
    private func artist(_ id: String) -> Found { .artist(Artist(id: id, name: id, artworkID: nil, albumCount: 1, isStarred: false)) }

    @Test func keepsTheLastFiveFoundAcrossALaunch() async {
        let store = LocalStore(directory: temporaryDirectory())
        let history = HistoryStore(store: store)
        history.add(.album(FakeRepository().album("1")))
        for id in ["1", "2", "3", "4"] { history.add(artist(id)) }
        #expect(history.found.count == 5, "an artist and an album may share an id")
        history.add(.song(song("s")))
        history.add(artist("2"))
        let expected = ["artist/2", "song/s", "artist/4", "artist/3", "artist/1"]
        #expect(history.found.map(\.id) == expected, "the album is the oldest; one found again only moves up")

        #expect(await eventually {
            let next = HistoryStore(store: store)
            await next.restore()
            return next.found.map(\.id) == expected
        })
        history.clearFound()
        #expect(await eventually { (await store.load(.recentlyFound) as [Found]?)?.isEmpty == true })
    }
}
