import Foundation
import QBitMacCore
import XCTest

@MainActor
final class ProfileMigrationTests: XCTestCase {
    func testMigratesLegacyProfileWhenTargetDoesNotExist() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeHarborMigrationTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("QBitMac/qbt-profile", isDirectory: true)
        let target = root.appendingPathComponent("FreeHarbor/qbt-profile", isDirectory: true)
        let configDir = legacy.appendingPathComponent("qBittorrent/config", isDirectory: true)
        try FileManager.default.createDirectory(at: configDir, withIntermediateDirectories: true)
        try Data("test-config".utf8).write(to: configDir.appendingPathComponent("qBittorrent.ini"))
        try Data("{}".utf8).write(to: legacy.appendingPathComponent("native-engine.pid"))

        let migrated = EngineManager.migrateLegacyProfileIfNeeded(from: legacy, to: target)

        XCTAssertTrue(migrated)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.appendingPathComponent("qBittorrent/config/qBittorrent.ini").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.appendingPathComponent("native-engine.pid").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
    }

    func testDoesNotOverwriteExistingFreeHarborProfile() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeHarborMigrationTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let legacy = root.appendingPathComponent("QBitMac/qbt-profile", isDirectory: true)
        let target = root.appendingPathComponent("FreeHarbor/qbt-profile", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("new".utf8).write(to: target.appendingPathComponent("marker.txt"))

        let migrated = EngineManager.migrateLegacyProfileIfNeeded(from: legacy, to: target)

        XCTAssertFalse(migrated)
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.appendingPathComponent("marker.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacy.path))
    }

    func testPrepareProfileSetsDefaultDownloadsPathForNewAndLegacyConfigs() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeHarborConfigTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let profile = root.appendingPathComponent("FreeHarbor/qbt-profile", isDirectory: true)
        let configURL = profile.appendingPathComponent("qBittorrent/config/qBittorrent.ini")

        // Fresh profile
        try EngineManager.prepareProfileConfiguration(at: profile, defaultSavePath: "/Users/test/Downloads")
        var contents = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("[BitTorrent]"))
        XCTAssertTrue(contents.contains("Session\\DefaultSavePath=/Users/test/Downloads"))

        // Legacy internal downloads path is upgraded to ~/Downloads
        let legacyConfig = """
        [BitTorrent]
        Session\\DefaultSavePath="/Users/test/Library/Application Support/QBitMac/qbt-profile/qBittorrent/downloads/"

        [WebUI]
        Address=127.0.0.1
        """
        try legacyConfig.write(to: configURL, atomically: true, encoding: .utf8)
        try EngineManager.prepareProfileConfiguration(at: profile, defaultSavePath: "/Users/test/Downloads")
        contents = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("Session\\DefaultSavePath=/Users/test/Downloads"))

        // User-customized save path is preserved
        let customConfig = """
        [BitTorrent]
        Session\\DefaultSavePath=/Volumes/Media/Torrents

        [WebUI]
        Address=127.0.0.1
        """
        try customConfig.write(to: configURL, atomically: true, encoding: .utf8)
        try EngineManager.prepareProfileConfiguration(at: profile, defaultSavePath: "/Users/test/Downloads")
        contents = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("Session\\DefaultSavePath=/Volumes/Media/Torrents"))
    }
}
