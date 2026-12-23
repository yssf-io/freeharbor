import QBitMacCore
import XCTest

final class CatalogServiceTests: XCTestCase {
    func testBundledCatalogSchemaAndVerifiedEntries() throws {
        let document = try JSONDecoder().decode(CatalogDocument.self, from: Data(contentsOf: bundledURL))
        XCTAssertEqual(document.version, 1)
        XCTAssertGreaterThanOrEqual(document.entries.count, 40)
        XCTAssertEqual(Set(document.entries.map(\.id)).count, document.entries.count)
        for entry in document.entries {
            XCTAssertFalse(entry.title.isEmpty)
            XCTAssertGreaterThan(entry.sizeBytes, 0)
            XCTAssertNotNil(entry.sourceURL)
            XCTAssertNotNil(URL(string: entry.magnetOrTorrentUrl), entry.id)
            XCTAssertFalse(entry.license.isEmpty, entry.id)
            XCTAssertEqual(entry.infoHash?.count, 40, entry.id)
            XCTAssertEqual(entry.normalizedInfoHash, entry.infoHash?.lowercased(), entry.id)
        }
        XCTAssertTrue(document.entries.contains { $0.needsSeeds })
        XCTAssertTrue(document.entries.contains { $0.magnetOrTorrentUrl.hasPrefix("magnet:") })
    }

    func testUnavailableRemoteUsesBundledFallback() async throws {
        let service = CatalogService(
            remoteURL: URL(string: "http://127.0.0.1:1/catalog.json")!,
            bundledURL: bundledURL
        )
        let result = try await service.loadCatalog()
        XCTAssertEqual(result.source, .bundled)
        XCTAssertGreaterThanOrEqual(result.entries.count, 40)
        XCTAssertNotNil(result.notice)
    }

    func testDirectBundledLoadHasNoRemoteFailureNotice() throws {
        let service = CatalogService(bundledURL: bundledURL)
        let result = try service.loadBundledCatalog()
        XCTAssertEqual(result.source, .bundled)
        XCTAssertGreaterThanOrEqual(result.entries.count, 40)
        XCTAssertNil(result.notice)
    }

    func testRemoteCatalogIsUsedWhenValid() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CatalogStubURLProtocol.self]
        let service = CatalogService(
            remoteURL: URL(string: "https://catalog.test/entries")!,
            bundledURL: bundledURL,
            session: URLSession(configuration: configuration)
        )
        let result = try await service.loadCatalog()
        XCTAssertEqual(result.source, .remote)
        XCTAssertEqual(result.entries.map(\.id), ["remote-entry"])
        XCTAssertNil(result.notice)
    }

    private var bundledURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/catalog.json")
    }
}

private final class CatalogStubURLProtocol: URLProtocol {
    private static let responseData = Data("""
    {
      "version": 1,
      "entries": [{
        "id": "remote-entry",
        "title": "Remote Entry",
        "category": "Test",
        "sizeBytes": 42,
        "description": "A remote test entry",
        "license": "CC0",
        "sourceUrl": "https://example.com/source",
        "magnetOrTorrentUrl": "magnet:?xt=urn:btih:0000000000000000000000000000000000000000",
        "tags": ["test"],
        "needsSeeds": false
      }]
    }
    """.utf8)

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseData)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
