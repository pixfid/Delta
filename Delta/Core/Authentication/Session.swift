import CryptoKit
import Foundation

/// What the user signs in with.
enum SignIn: Sendable {
    case password(username: String, password: String)
    /// Made on the server for one app, and revoked there without touching the password.
    case apiKey(String)
}

/// A signed-in connection. The password itself is never kept: the server
/// accepts md5(password + salt), and that is all the app stores.
struct Session: Codable, Hashable, Sendable {
    let baseURL: URL
    let username: String
    let token: String
    let salt: String
    /// Used instead of the name, token and salt: the server refuses both at once.
    let apiKey: String?

    init(baseURL: URL, username: String, token: String, salt: String) {
        self.baseURL = baseURL
        self.username = username
        self.token = token
        self.salt = salt
        apiKey = nil
    }

    init(baseURL: URL, username: String, apiKey: String) {
        self.baseURL = baseURL
        self.username = username
        self.apiKey = apiKey
        token = ""
        salt = ""
    }

    init(baseURL: URL, username: String, password: String) {
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { $0.map { String(format: "%02x", $0) }.joined() }
        self.init(baseURL: baseURL, username: username, token: Self.token(password: password, salt: salt), salt: salt)
    }

    static func token(password: String, salt: String) -> String {
        Insecure.MD5.hash(data: Data((password + salt).utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
