import Foundation

struct AuthenticationService: Sendable {
    /// Follows redirects: a server behind a proxy may move http to https.
    var probeSession: URLSession = .shared
    var apiSession: URLSession = .api

    func connect(address: String, with signIn: SignIn) async throws -> Session {
        let base = try await reach(ServerAddress.candidates(for: address))
        switch signIn {
        case .password(let username, let password):
            let session = Session(baseURL: base, username: username, password: password)
            try await APIClient(session: session, urlSession: apiSession).perform("ping")
            return session
        case .apiKey(let key):
            return Session(baseURL: base, username: try await owner(of: key, base), apiKey: key)
        }
    }

    private func owner(of key: String, _ base: URL) async throws -> String {
        let client = APIClient(session: Session(baseURL: base, username: "", apiKey: key), urlSession: apiSession)
        do {
            let payload: TokenInfoPayload = try await client.call("tokenInfo")
            return payload.tokenInfo.username
        } catch APIError.unauthorized {
            throw APIError.keyRefused
        } catch APIError.server, APIError.badResponse { // asks for a name, or doesn't know the method
            throw APIError.keysUnsupported
        }
    }

    /// Finds the first address where a server answers, before any credentials are sent.
    private func reach(_ candidates: [URL]) async throws -> URL {
        var failure: any Error = APIError.unreachable
        for candidate in candidates {
            do {
                return try await probe(candidate)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // "Not a server" says more than the refused connection of the other scheme.
                if failure as? APIError != .notAServer { failure = error }
            }
        }
        throw failure
    }

    private func probe(_ base: URL) async throws -> URL {
        let method = "getOpenSubsonicExtensions" // the one method open without signing in
        var request = URLRequest(url: APIClient.endpoint(method, base: base).appending(queryItems: [.init(name: "f", value: "json")]))
        request.timeoutInterval = 8
        do {
            let (data, response) = try await probeSession.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  (try? Envelope<EmptyPayload>.decode(data)) != nil else { throw APIError.notAServer }
            guard let final = http.url, final.path().hasSuffix("/rest/" + method) else { return base }
            if base.scheme == "https", final.scheme != "https" { throw APIError.insecureConnection }
            return try ServerAddress.base(String(final.absoluteString.prefix { $0 != "?" }.dropLast(method.count + 1)))
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw APIError(error)
        }
    }
}
