import OSLog

/// Never log URLs of `stream`: they carry the access token.
extension Logger {
    private static let subsystem = "app.projectdelta.player"
    static let network = Logger(subsystem: subsystem, category: "network")
    static let playback = Logger(subsystem: subsystem, category: "playback")
    static let storage = Logger(subsystem: subsystem, category: "storage")
}
