import CryptoKit
import QBitAPI
import QBitMacCore
import XCTest

@MainActor
final class EngineEndToEndTests: XCTestCase {
    func testEngineAPIAndShutdown() async throws {
        guard ProcessInfo.processInfo.environment["QBT_RUN_ENGINE_TESTS"] == "1" else {
            throw XCTSkip("Set QBT_RUN_ENGINE_TESTS=1 to launch the real engine.")
        }

        let profile = FileManager.default.temporaryDirectory
            .appendingPathComponent("QBitMacTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: profile) }

        let engine = try EngineManager(profileURL: profile)
        do {
            let connection = try await engine.start()
            XCTAssertEqual(connection.baseURL.host, "127.0.0.1")
            let client = QBitAPIClient(connection: connection)
            var snapshot = try await authenticateAndSync(client: client)
            XCTAssertGreaterThan(snapshot.rid, 0)

            let torrentURL = try makeLocalTorrent(in: profile)
            try await client.addTorrent(fileURL: torrentURL, savePath: profile.path, stopped: true)
            var torrent: Torrent?
            for _ in 0..<50 {
                torrent = snapshot.torrents.values.first(where: { $0.name == "QBitMac Smoke Test" })
                if let torrent, !torrent.state.hasPrefix("checking") {
                    break
                }
                try await Task.sleep(for: .milliseconds(100))
                snapshot = try await client.syncMainData()
            }
            let addedTorrent = try XCTUnwrap(torrent)
            XCTAssertTrue(addedTorrent.isStopped, "Unexpected state after stopped add: \(addedTorrent.state)")
            XCTAssertNotNil(addedTorrent.infoHashV1)
            XCTAssertTrue(addedTorrent.magnetURI.hasPrefix("magnet:"))
            XCTAssertEqual(addedTorrent.savePath, profile.path)

            let files = try await client.torrentFiles(hash: addedTorrent.hash)
            XCTAssertEqual(files.count, 1)
            try await client.setFilePriority(hash: addedTorrent.hash, fileIDs: [0], priority: .high)
            let updatedFiles = try await client.torrentFiles(hash: addedTorrent.hash)
            XCTAssertEqual(updatedFiles.first?.priority, .high)

            let trackers = try await client.torrentTrackers(hash: addedTorrent.hash)
            XCTAssertFalse(trackers.isEmpty)
            let fullPeers = try await client.torrentPeers(hash: addedTorrent.hash)
            let deltaPeers = try await client.torrentPeers(hash: addedTorrent.hash)
            XCTAssertGreaterThan(deltaPeers.rid, fullPeers.rid)
            XCTAssertTrue(deltaPeers.peers.isEmpty)

            try await client.recheckTorrents(hashes: [addedTorrent.hash])
            try await client.startTorrents(hashes: [addedTorrent.hash])
            try await client.stopTorrents(hashes: [addedTorrent.hash])
            let preferences = try await client.preferences()
            XCTAssertFalse(preferences.savePath.isEmpty)
            let preferenceUpdate = PreferenceUpdate(
                savePath: preferences.savePath,
                downloadLimit: 0,
                uploadLimit: 0,
                listenPort: preferences.listenPort,
                maximumRatio: 2,
                maximumRatioEnabled: true,
                maximumSeedingTime: 90,
                maximumSeedingTimeEnabled: true
            )
            try await client.setPreferences(preferenceUpdate)
            let updatedPreferences = try await client.preferences()
            XCTAssertEqual(updatedPreferences.downloadLimit, 0)
            XCTAssertEqual(updatedPreferences.maximumRatio, 2)
            XCTAssertEqual(updatedPreferences.maximumSeedingTime, 90)
            try await client.deleteTorrents(hashes: [addedTorrent.hash], deleteFiles: true)

            for _ in 0..<50 where snapshot.torrents[addedTorrent.hash] != nil {
                try await Task.sleep(for: .milliseconds(100))
                snapshot = try await client.syncMainData()
            }
            XCTAssertNil(snapshot.torrents[addedTorrent.hash])

            let config = try String(
                contentsOf: profile.appendingPathComponent("qBittorrent/config/qBittorrent.ini"),
                encoding: .utf8
            )
            XCTAssertTrue(config.contains("[WebUI]"))
            XCTAssertTrue(config.contains("Address=127.0.0.1"))
            XCTAssertTrue(config.contains("LocalHostAuth=true"))

            await engine.stop()
            XCTAssertFalse(engine.isRunning)
            XCTAssertEqual(engine.state, .stopped)
        }
        catch {
            await engine.stop()
            throw error
        }
    }

    private func authenticateAndSync(client: QBitAPIClient) async throws -> MainDataSnapshot {
        var lastError: Error?
        for _ in 0..<50 {
            do {
                try await client.login()
                return try await client.syncMainData()
            }
            catch QBitAPIError.authenticationFailed {
                throw QBitAPIError.authenticationFailed
            }
            catch {
                lastError = error
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        throw lastError ?? QBitAPIError.invalidResponse
    }

    private func makeLocalTorrent(in directory: URL) throws -> URL {
        // A trackerless, one-byte metainfo file exercises add/start/stop/delete without network traffic.
        var data = Data("d4:infod6:lengthi1e4:name18:QBitMac Smoke Test12:piece lengthi16384e6:pieces20:".utf8)
        data.append(contentsOf: Insecure.SHA1.hash(data: Data([0])))
        data.append(contentsOf: Data("ee".utf8))
        let url = directory.appendingPathComponent("smoke-test.torrent")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }
}
