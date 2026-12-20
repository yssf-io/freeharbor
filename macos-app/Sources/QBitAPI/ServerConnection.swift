import Foundation

/// Describes any qBittorrent WebAPI server, local or remote.
public struct ServerConnection: Equatable, Sendable {
    public let baseURL: URL
    public let username: String
    public let password: String

    public init(baseURL: URL, username: String, password: String) throws {
        guard let scheme = baseURL.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              baseURL.host != nil
        else {
            throw QBitAPIError.invalidBaseURL
        }

        var normalizedURL = baseURL
        if !normalizedURL.absoluteString.hasSuffix("/") {
            normalizedURL.appendPathComponent("")
        }

        self.baseURL = normalizedURL
        self.username = username
        self.password = password
    }

    public static func localhost(port: Int, username: String = "admin", password: String) -> ServerConnection {
        // The inputs originate from the local engine launcher and are validated there.
        try! ServerConnection(
            baseURL: URL(string: "http://127.0.0.1:\(port)/")!,
            username: username,
            password: password
        )
    }

    var origin: String {
        var components = URLComponents()
        components.scheme = baseURL.scheme
        components.host = baseURL.host
        components.port = baseURL.port
        return components.string ?? baseURL.absoluteString
    }

    func endpoint(_ path: String) -> URL {
        baseURL.appendingPathComponent(path)
    }
}
