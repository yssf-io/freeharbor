import Foundation

public struct CatalogEntry: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let infoHash: String?
    public let category: String
    public let sizeBytes: Int64
    public let description: String
    public let license: String
    public let sourceUrl: String
    public let magnetOrTorrentUrl: String
    public let tags: [String]
    public let needsSeeds: Bool

    public var sourceURL: URL? { URL(string: sourceUrl) }
    public var sourceHost: String { sourceURL?.host ?? "Project source" }

    public var normalizedInfoHash: String? {
        if let infoHash, !infoHash.isEmpty {
            return infoHash.lowercased()
        }
        guard let components = URLComponents(string: magnetOrTorrentUrl),
              let exactTopic = components.queryItems?.first(where: { $0.name == "xt" })?.value,
              exactTopic.lowercased().hasPrefix("urn:btih:")
        else {
            return nil
        }
        return String(exactTopic.dropFirst("urn:btih:".count)).lowercased()
    }
}

public struct CatalogDocument: Codable, Sendable {
    public let version: Int
    public let entries: [CatalogEntry]
}

public enum CatalogSource: String, Sendable {
    case remote = "Remote catalog"
    case bundled = "Bundled catalog"
}

public struct CatalogLoadResult: Sendable {
    public let entries: [CatalogEntry]
    public let source: CatalogSource
    public let notice: String?
}
