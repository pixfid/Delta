import Foundation
import OSLog

/// Sends Subsonic requests and unwraps the response envelope.
///
/// Requests are form-encoded POSTs, which the server accepts for every method:
/// credentials stay out of URLs, and a queue of thousands of ids fits.
final class APIClient: Sendable {
    let session: Session
    private let urlSession: URLSession
    private let onUnauthorized: @Sendable () -> Void

    init(session: Session, urlSession: URLSession = .api, onUnauthorized: @escaping @Sendable () -> Void = {}) {
        self.session = session
        self.urlSession = urlSession
        self.onUnauthorized = onUnauthorized
    }

    func call<Payload: Decodable & Sendable>(
        _ method: String, _ parameters: [URLQueryItem] = [], as type: Payload.Type = Payload.self, retries: Bool = true,
        timeout: TimeInterval? = nil
    ) async throws -> Payload {
        let data = try await body(method, parameters, retries: retries, timeout: timeout)
        return try unwrap(data)
    }

    /// Runs a method whose answer carries nothing but its status.
    func perform(_ method: String, _ parameters: [URLQueryItem] = [], retries: Bool = true, timeout: TimeInterval? = nil) async throws {
        let _: EmptyPayload = try await call(method, parameters, retries: retries, timeout: timeout)
    }

    /// Fetches binary content; an API error comes back as JSON with HTTP 200.
    func data(_ method: String, _ parameters: [URLQueryItem]) async throws -> Data {
        let data = try await body(method, parameters, retries: true)
        if data.first == UInt8(ascii: "{") {
            let _: EmptyPayload = try unwrap(data)
        }
        return data
    }

    /// AVPlayer opens this itself, so here the credentials have to be in the URL.
    func url(_ method: String, _ parameters: [URLQueryItem]) -> URL {
        let url = Self.endpoint(method, base: session.baseURL)
        let query = Self.form(parameters + authentication)
        return URL(string: url.absoluteString + "?" + query) ?? url
    }

    /// The server's own methods beside the Subsonic ones: plain JSON, no envelope.
    /// They are GETs, so the credentials go in the URL, as with streams.
    func get<Payload: Decodable & Sendable>(_ path: String, as type: Payload.Type = Payload.self) async throws -> Payload {
        let address = session.baseURL.appending(path: path).absoluteString
        guard let url = URL(string: address + "?" + Self.form(authentication)) else { throw APIError.badResponse }
        do {
            return try JSONDecoder().decode(Payload.self, from: try await send(URLRequest(url: url)))
        } catch let error as URLError {
            throw Self.map(error, method: "get")
        }
    }

    static func endpoint(_ method: String, base: URL) -> URL {
        base.appending(path: "rest").appending(path: method)
    }

    private var authentication: [URLQueryItem] {
        let credentials: [URLQueryItem] = if let key = session.apiKey { [.init(name: "apiKey", value: key)] } else {
            [.init(name: "u", value: session.username), .init(name: "t", value: session.token), .init(name: "s", value: session.salt)]
        }
        return credentials + [.init(name: "v", value: "1.16.1"), .init(name: "c", value: "Delta"), .init(name: "f", value: "json")]
    }

    private func body(_ method: String, _ parameters: [URLQueryItem], retries: Bool, timeout: TimeInterval? = nil) async throws -> Data {
        var request = URLRequest(url: Self.endpoint(method, base: session.baseURL))
        request.httpMethod = "POST"
        if let timeout { request.timeoutInterval = timeout }
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.form(parameters + authentication).utf8)
        do {
            return try await send(request)
        } catch let error as URLError where retries && error.code == .networkConnectionLost {
            // A kept-alive connection the server had already closed. URLSession
            // repeats only GETs by itself.
            return try await mapped { try await self.send(request) }
        } catch let error as URLError {
            throw Self.map(error, method: method)
        }
    }

    private func mapped(_ work: () async throws -> Data) async throws -> Data {
        do { return try await work() } catch let error as URLError { throw Self.map(error, method: "retry") }
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await urlSession.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
        guard http.statusCode == 200 else { throw APIError.http(http.statusCode) }
        return data
    }

    private func unwrap<Payload: Decodable>(_ data: Data) throws -> Payload {
        do {
            return try Envelope<Payload>.decode(data)
        } catch APIError.unauthorized {
            onUnauthorized()
            throw APIError.unauthorized
        }
    }

    private static func map(_ error: URLError, method: String) -> any Error {
        if error.code == .cancelled { return CancellationError() }
        Logger.network.notice("\(method, privacy: .public) failed: \(error.code.rawValue)")
        return APIError(error)
    }

    /// Strict form encoding: "+" and "&" in names must survive.
    static func form(_ items: [URLQueryItem]) -> String {
        items.map { "\(encode($0.name))=\(encode($0.value ?? ""))" }.joined(separator: "&")
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    private static func encode(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}

extension URLSession {
    /// One session for the whole app, so connections are reused.
    static let api: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil // artwork has its own cache, lists must be fresh
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: configuration, delegate: RedirectRefuser(), delegateQueue: nil)
    }()
}

/// The address is resolved through redirects once, when connecting. Later a
/// redirect could carry the credentials to another host.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}
