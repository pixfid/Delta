import Foundation

/// Turns what a person types ("192.168.1.5:4533", "music.example.com/sub")
/// into base URLs to try, in order.
enum ServerAddress {
    static func candidates(for input: String) throws -> [URL] {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw APIError.invalidAddress }
        if text.contains("://") {
            return [try base(text)]
        }
        let https = try base("https://" + text)
        // A home server rarely has a certificate. For a public name the app
        // never falls back to plain HTTP by itself: the password hash and the
        // music would travel in the open without the user knowing.
        guard isLocal(https) else { return [https] }
        return [try base("http://" + text), https]
    }

    static func base(_ text: String) throws -> URL {
        guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https", let host = parts.host, !host.isEmpty
        else { throw APIError.invalidAddress }
        parts.scheme = scheme
        parts.user = nil
        parts.password = nil
        parts.query = nil
        parts.fragment = nil
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if parts.path.hasSuffix("/rest") { parts.path.removeLast(5) }
        guard let url = parts.url else { throw APIError.invalidAddress }
        return url
    }

    static func isLocal(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased() else { return false }
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan") || host.hasSuffix(".home.arpa") { return true }
        if host.contains(":") { // IPv6: loopback, link-local, unique local
            return host == "::1" || host.hasPrefix("fe80:") || host.hasPrefix("fc") || host.hasPrefix("fd")
        }
        if !host.contains(".") { return true }
        let octets = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        guard octets.count == 4, let a = octets[0], let b = octets[1], octets[2] != nil, octets[3] != nil else { return false }
        switch (a, b) {
        case (10, _), (127, _), (192, 168), (169, 254): return true
        case (172, 16...31), (100, 64...127): return true // private; carrier-grade NAT, used by Tailscale
        default: return false
        }
    }

    /// Plain HTTP to a host outside the local network.
    static func isExposed(_ url: URL) -> Bool { url.scheme == "http" && !isLocal(url) }
}
