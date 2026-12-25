import Foundation
import Observation

/// Who is signed in. The only place that changes the stored credentials.
@MainActor @Observable
final class SessionStore {
    private(set) var session: Session?
    /// Why the user was signed out, when it wasn't their choice.
    private(set) var notice: APIError?
    private(set) var lastAddress: String
    private(set) var lastUsername: String

    @ObservationIgnored private let credentials: any CredentialStore
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let service: AuthenticationService

    init(credentials: any CredentialStore = KeychainStore(), defaults: UserDefaults = .standard,
         service: AuthenticationService = .init()) {
        self.credentials = credentials
        self.defaults = defaults
        self.service = service
        session = credentials.load()
        lastAddress = defaults.string(forKey: "lastAddress") ?? ""
        lastUsername = defaults.string(forKey: "lastUsername") ?? ""
    }

    func connect(address: String, username: String, password: String) async throws {
        let session = try await service.connect(address: address, username: username, password: password)
        try Task.checkCancellation()
        // Without the keychain the session still works until the app quits.
        try? credentials.save(session)
        lastAddress = session.baseURL.absoluteString
        lastUsername = username
        defaults.set(lastAddress, forKey: "lastAddress")
        defaults.set(lastUsername, forKey: "lastUsername")
        notice = nil
        self.session = session
    }

    func signOut() { end(notice: nil) }

    /// The server stopped accepting the token: the password was changed.
    func expire(_ expired: Session) {
        guard session == expired else { return }
        end(notice: .unauthorized)
    }

    private func end(notice: APIError?) {
        credentials.delete()
        self.notice = notice
        session = nil
    }
}
