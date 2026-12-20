import Foundation

public enum CatalogServiceError: Error, LocalizedError {
    case invalidResponse
    case httpStatus(Int)
    case emptyCatalog
    case bundledCatalogUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .invalidResponse:
            "The catalog response was not valid JSON."
        case let .httpStatus(status):
            "The catalog server returned HTTP \(status)."
        case .emptyCatalog:
            "The catalog contains no entries."
        case let .bundledCatalogUnavailable(message):
            "The remote catalog and bundled fallback could not be loaded. \(message)"
        }
    }
}

public struct CatalogService {
    public static let defaultRemoteURL = URL(
        string: "https://raw.githubusercontent.com/qbittorrent/QBitMac/main/macos-app/Resources/catalog.json"
    )!

    private let remoteURL: URL
    private let bundledURL: URL?
    private let session: URLSession

    public init(
        remoteURL: URL = defaultRemoteURL,
        bundledURL: URL? = nil,
        session: URLSession? = nil
    ) {
        self.remoteURL = remoteURL
        self.bundledURL = bundledURL ?? Self.defaultBundledURL
        if let session {
            self.session = session
        }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 8
            configuration.timeoutIntervalForResource = 15
            configuration.httpAdditionalHeaders = [
                "Accept": "application/json",
                "User-Agent": "QBitMac/0.3"
            ]
            self.session = URLSession(configuration: configuration)
        }
    }

    public func loadBundledCatalog() throws -> CatalogLoadResult {
        CatalogLoadResult(entries: try loadBundledEntries(), source: .bundled, notice: nil)
    }

    public func loadCatalog() async throws -> CatalogLoadResult {
        do {
            let entries = try await fetchRemoteEntries()
            return CatalogLoadResult(entries: entries, source: .remote, notice: nil)
        }
        catch {
            do {
                let entries = try loadBundledEntries()
                return CatalogLoadResult(
                    entries: entries,
                    source: .bundled,
                    notice: "Remote catalog unavailable. Showing bundled entries."
                )
            }
            catch {
                throw CatalogServiceError.bundledCatalogUnavailable(error.localizedDescription)
            }
        }
    }

    private func fetchRemoteEntries() async throws -> [CatalogEntry] {
        let (data, response) = try await session.data(from: remoteURL)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw CatalogServiceError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            throw CatalogServiceError.httpStatus(httpResponse.statusCode)
        }
        return try decodeEntries(data)
    }

    private func loadBundledEntries() throws -> [CatalogEntry] {
        guard let bundledURL else {
            throw CatalogServiceError.emptyCatalog
        }
        return try decodeEntries(try Data(contentsOf: bundledURL))
    }

    private func decodeEntries(_ data: Data) throws -> [CatalogEntry] {
        let document = try JSONDecoder().decode(CatalogDocument.self, from: data)
        guard document.version == 1 else {
            throw CatalogServiceError.invalidResponse
        }
        let entries = document.entries
        let validEntries = entries.filter {
            !$0.id.isEmpty && !$0.title.isEmpty && $0.sizeBytes > 0
                && Self.isHTTPURL($0.sourceUrl) && Self.isDownloadURL($0.magnetOrTorrentUrl)
        }
        guard !validEntries.isEmpty, validEntries.count == entries.count else {
            throw CatalogServiceError.emptyCatalog
        }
        guard Set(entries.map(\.id)).count == entries.count else {
            throw CatalogServiceError.invalidResponse
        }
        return entries
    }

    private static func isHTTPURL(_ value: String) -> Bool {
        guard let url = URL(string: value), let scheme = url.scheme?.lowercased() else {
            return false
        }
        return ["http", "https"].contains(scheme) && url.host != nil
    }

    private static func isDownloadURL(_ value: String) -> Bool {
        guard let url = URL(string: value), url.scheme?.lowercased() == "magnet" else {
            return isHTTPURL(value)
        }
        return true
    }

    private static var defaultBundledURL: URL? {
        if let resource = Bundle.main.url(forResource: "catalog", withExtension: "json") {
            return resource
        }
        let developmentResource = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Catalog
            .deletingLastPathComponent() // QBitMacCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // macos-app
            .appendingPathComponent("Resources/catalog.json")
        return FileManager.default.fileExists(atPath: developmentResource.path) ? developmentResource : nil
    }
}
