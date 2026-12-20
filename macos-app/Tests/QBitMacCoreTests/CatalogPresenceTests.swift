@testable import QBitMacCore
import XCTest

final class CatalogPresenceTests: XCTestCase {
    func testExistingArchTorrentMatchesCaseInsensitiveInfoHash() throws {
        let arch = try bundledEntry(id: "arch-linux-2026-12-01")
        let existingHashes: Set<String> = ["183B68F910FF6D73EAAC7E06D65042324B09C413"]
        XCTAssertTrue(CatalogPresence.contains(arch, in: existingHashes))
        XCTAssertFalse(CatalogPresence.contains(arch, in: ["05d44bf8a9501c5043eea21dbc12707317923b86"]))
    }

    func testTorrentURLUsesCatalogInfoHash() throws {
        let wikipedia = try bundledEntry(id: "kiwix-wikipedia-en-top-100-2026-11")
        XCTAssertEqual(wikipedia.normalizedInfoHash, "05d44bf8a9501c5043eea21dbc12707317923b86")
        XCTAssertTrue(CatalogPresence.contains(
            wikipedia,
            in: ["05D44BF8A9501C5043EEA21DBC12707317923B86"]
        ))
    }

    func testMagnetProvidesHashWhenOptionalFieldIsMissing() throws {
        let entry = try JSONDecoder().decode(CatalogEntry.self, from: Data("""
        {
          "id": "magnet-entry",
          "title": "Magnet Entry",
          "category": "Test",
          "sizeBytes": 42,
          "description": "Test",
          "license": "CC0",
          "sourceUrl": "https://example.com",
          "magnetOrTorrentUrl": "magnet:?xt=urn:btih:183b68f910ff6d73eaac7e06d65042324b09c413&dn=arch",
          "tags": [],
          "needsSeeds": false
        }
        """.utf8))
        XCTAssertEqual(entry.normalizedInfoHash, "183b68f910ff6d73eaac7e06d65042324b09c413")
    }

    @MainActor
    func testDefaultCatalogLoadsBundledWithoutRemoteFailureNotice() async {
        let suiteName = "CatalogDefaultsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let state = AppState(userDefaults: defaults)
        await state.loadCatalog()
        XCTAssertEqual(state.catalogSource, .bundled)
        XCTAssertEqual(state.catalogEntries.count, 7)
        XCTAssertNil(state.catalogNotice)
    }

    @MainActor
    func testPersistedExploreAdditionIsPresentWithoutTorrentList() throws {
        let suiteName = "CatalogPresenceTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(["kiwix-wikipedia-en-top-100-2026-11"], forKey: "AddedCatalogIDs")
        let state = AppState(userDefaults: defaults)
        XCTAssertTrue(state.isCatalogEntryPresent(try bundledEntry(id: "kiwix-wikipedia-en-top-100-2026-11")))
    }

    private func bundledEntry(id: String) throws -> CatalogEntry {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Resources/catalog.json")
        let document = try JSONDecoder().decode(CatalogDocument.self, from: Data(contentsOf: url))
        return try XCTUnwrap(document.entries.first { $0.id == id })
    }
}
