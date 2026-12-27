import Foundation
import Testing
@testable import Delta

/// The stub answers for one host, so the tests take turns.
@Suite(.serialized) @MainActor struct FileSharingTests {
    let directory = temporaryDirectory()

    private func share(_ song: Song, kept: URL? = nil, _ answer: @escaping StubProtocol.Handler) async -> Result<URL, any Error>? {
        let sharing = FileSharing(repository: FakeRepository(), urlSession: StubProtocol.session(host: "share.test", answer), directory: directory) { _ in kept }
        var result: Result<URL, any Error>?
        sharing.start(song, then: { result = .success($0) }, failed: { result = .failure($0) })
        #expect(sharing.song == song)
        _ = await eventually { result != nil }
        #expect(sharing.song == nil)
        return result
    }

    @Test func theOriginalComesUnderAReadableName() async throws {
        let file = try #require(await share(song("1", title: "Back/Forth", artist: "AC/DC")) { _, _ in (200, Data("fLaC audio".utf8)) }).get()
        #expect(file.lastPathComponent == "AC_DC - Back_Forth.flac")
        #expect(try String(contentsOf: file, encoding: .utf8) == "fLaC audio")
    }

    @Test func aDownloadedSongNeedsNoServerAndStays() async throws {
        let kept = temporaryDirectory()
        try FileManager.default.createDirectory(at: kept, withIntermediateDirectories: true)
        let local = kept.appending(path: "0a1b.mp3")
        try Data("mine".utf8).write(to: local)
        let file = try #require(await share(song("1"), kept: local) { _, _ in Issue.record("the server is not needed"); return (500, Data()) }).get()
        #expect(file.lastPathComponent == "Artist - Song 1.mp3")
        #expect(try String(contentsOf: file, encoding: .utf8) == "mine")
        #expect(FileManager.default.fileExists(atPath: local.path(percentEncoded: false)))
    }

    @Test func aRefusalIsNotSharedAsMusic() async throws {
        let refusal = Data(#"{"subsonic-response":{"status":"failed","error":{"code":70,"message":"no"}}}"#.utf8)
        let refused = try #require(await share(song("1")) { _, _ in (200, refusal) })
        #expect(throws: APIError.notFound) { try refused.get() }
        let missing = try #require(await share(song("1")) { _, _ in (404, Data()) })
        #expect(throws: APIError.http(404)) { try missing.get() }
    }

    @Test func aCancelledSongIsNotPresented() async {
        let sharing = FileSharing(repository: FakeRepository(), urlSession: StubProtocol.session(host: "share.test") { request, _ in
            if request.url!.lastPathComponent == "slow" { Thread.sleep(forTimeInterval: 0.2) }
            return (200, Data("ID3".utf8))
        }, directory: directory) { _ in nil }
        var shared: [String] = []
        sharing.start(song("slow"), then: { shared.append($0.lastPathComponent) }, failed: { _ in Issue.record("a cancelled song reports nothing") })
        try? await Task.sleep(for: .milliseconds(50))
        sharing.start(song("2"), then: { shared.append($0.lastPathComponent) }, failed: { _ in Issue.record("it should arrive") })
        #expect(await eventually { !shared.isEmpty })
        try? await Task.sleep(for: .milliseconds(300))
        #expect(shared == ["Artist - Song 2.mp3"])
    }

    @Test func theExtensionTellsWhatTheFileIs() {
        // The server streams Monkey's Audio as FLAC and says so in `suffix`, but gives the original.
        #expect(FileSharing.fileExtension(mimeType: "application/octet-stream", head: Data("MAC ".utf8), song: song("1")) == "ape")
        #expect(FileSharing.fileExtension(mimeType: "audio/mpeg", head: Data([0xFF, 0xFB]), song: song("1")) == "mp3")
        #expect(FileSharing.fileExtension(mimeType: nil, head: Data([0x1A, 0x45, 0xDF, 0xA3]), song: song("1")) == "mka")
        #expect(FileSharing.fileExtension(mimeType: nil, head: Data(), song: song("1", suffix: "OPUS")) == "opus")
    }

    @Test func aLongNameFitsTheFileSystem() {
        let name = FileSharing.name(for: song("1", title: String(repeating: "ы", count: 300)), extension: "flac")
        #expect(name.utf8.count <= 255 && name.hasSuffix(".flac"))
    }
}
