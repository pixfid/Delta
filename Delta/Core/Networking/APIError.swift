import Foundation

enum APIError: Error, Equatable, Sendable {
    case invalidAddress
    case offline
    case unreachable
    case timedOut
    case insecureConnection
    case notAServer
    case unauthorized
    case keyRefused
    case keysUnsupported
    case notFound
    case http(Int)
    case server(code: Int, message: String)
    case badResponse

    init(_ error: URLError) {
        self = switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: .offline
        case .timedOut: .timedOut
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot, .clientCertificateRejected,
             .appTransportSecurityRequiresSecureConnection: .insecureConnection
        case .badURL, .unsupportedURL: .invalidAddress
        default: .unreachable
        }
    }

    init(code: Int, message: String) {
        self = switch code {
        case 40, 41, 43, 44: .unauthorized
        case 70: .notFound
        default: .server(code: code, message: message)
        }
    }

    var isConnectivity: Bool {
        switch self {
        case .offline, .unreachable, .timedOut: true
        default: false
        }
    }
}

extension APIError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .invalidAddress: String(localized: "This doesn’t look like a server address.")
        case .offline: String(localized: "No network connection.")
        case .unreachable: String(localized: "The server isn’t answering. Check the address and that the server is running.")
        case .timedOut: String(localized: "The server took too long to answer.")
        case .insecureConnection: String(localized: "A secure connection couldn’t be made. Check the server’s certificate, or type http:// for a server without one.")
        case .notAServer: String(localized: "Something answers at this address, but it isn’t a CueSonic server.")
        case .unauthorized: String(localized: "Wrong user name or password.")
        case .keyRefused: String(localized: "The server doesn’t accept this key.")
        case .keysUnsupported: String(localized: "This server doesn’t accept API keys. Sign in with a password.")
        case .notFound: String(localized: "This is no longer in the library.")
        case .http(let status): String(localized: "The server answered with error \(status).")
        case .server(_, let message): message
        case .badResponse: String(localized: "The server’s answer couldn’t be read.")
        }
    }
}
