import XCTest
@testable import QBitAPI

final class MainDataSynchronizerTests: XCTestCase {
    func testFullSnapshotThenDeltaPreservesUnchangedFields() throws {
        var synchronizer = MainDataSynchronizer()
        let full = try decode("""
        {
          "rid": 1,
          "full_update": true,
          "torrents": {
            "abc": {
              "infohash_v1": "ABC",
              "infohash_v2": "DEF",
              "magnet_uri": "magnet:?xt=urn:btih:ABC&dn=Ubuntu",
              "name": "Ubuntu",
              "state": "downloading",
              "size": 5000,
              "total_size": 6000,
              "progress": 0.25,
              "dlspeed": 100,
              "upspeed": 20,
              "eta": 40,
              "ratio": 0.5,
              "num_seeds": 2,
              "num_leechs": 3,
              "save_path": "/tmp",
              "category": "Linux",
              "tags": "iso, civic"
            }
          },
          "server_state": {
            "connection_status": "connected",
            "dht_nodes": 42,
            "dl_info_speed": 100,
            "up_info_speed": 20
          },
          "categories": {"Linux": {"name": "Linux", "savePath": "/tmp"}},
          "tags": ["iso", "civic"]
        }
        """)
        _ = synchronizer.apply(full)

        let delta = try decode("""
        {
          "rid": 2,
          "torrents": {"abc": {"progress": 0.5, "dlspeed": 250}},
          "server_state": {"dht_nodes": 43, "dl_info_speed": 250},
          "tags": ["verified"]
        }
        """)
        let snapshot = synchronizer.apply(delta)
        let torrent = try XCTUnwrap(snapshot.torrents["abc"])

        XCTAssertEqual(snapshot.rid, 2)
        XCTAssertEqual(torrent.name, "Ubuntu")
        XCTAssertEqual(torrent.infoHashV1, "ABC")
        XCTAssertEqual(torrent.infoHashV2, "DEF")
        XCTAssertEqual(torrent.magnetURI, "magnet:?xt=urn:btih:ABC&dn=Ubuntu")
        XCTAssertEqual(torrent.size, 5000)
        XCTAssertEqual(torrent.totalSize, 6000)
        XCTAssertEqual(torrent.progress, 0.5)
        XCTAssertEqual(torrent.downloadSpeed, 250)
        XCTAssertEqual(torrent.uploadSpeed, 20)
        XCTAssertEqual(torrent.peerCount, 5)
        XCTAssertEqual(torrent.savePath, "/tmp")
        XCTAssertEqual(torrent.tags, ["iso", "civic"])
        XCTAssertEqual(snapshot.serverState.dhtNodes, 43)
        XCTAssertEqual(snapshot.serverState.uploadSpeed, 20)
        XCTAssertEqual(snapshot.categories["Linux"]?.savePath, "/tmp")
        XCTAssertEqual(snapshot.tags, ["iso", "civic", "verified"])
    }

    func testRemovalAndFullUpdateResetStaleState() throws {
        var synchronizer = MainDataSynchronizer()
        _ = synchronizer.apply(try decode("""
        {
          "rid": 1,
          "full_update": true,
          "torrents": {
            "one": {"name": "One", "dlspeed": 10},
            "two": {"name": "Two", "dlspeed": 20}
          },
          "tags": ["old"]
        }
        """))
        _ = synchronizer.apply(try decode("""
        {"rid": 2, "torrents_removed": ["one"], "tags_removed": ["old"]}
        """))

        XCTAssertNil(synchronizer.snapshot.torrents["one"])
        XCTAssertNotNil(synchronizer.snapshot.torrents["two"])
        XCTAssertTrue(synchronizer.snapshot.tags.isEmpty)

        let reset = synchronizer.apply(try decode("""
        {
          "rid": 1,
          "full_update": true,
          "torrents": {"three": {"name": "Three", "state": "stoppedDL"}}
        }
        """))
        XCTAssertEqual(reset.torrents.count, 1)
        XCTAssertNil(reset.torrents["two"])
        XCTAssertEqual(reset.torrents["three"]?.name, "Three")
        XCTAssertEqual(reset.serverState, .empty)
    }

    func testDeltaCanInsertNewTorrent() throws {
        var synchronizer = MainDataSynchronizer()
        let snapshot = synchronizer.apply(try decode("""
        {"rid": 4, "torrents": {"new": {"name": "New", "state": "queuedDL"}}}
        """))
        XCTAssertEqual(snapshot.torrents["new"]?.name, "New")
        XCTAssertEqual(snapshot.torrents["new"]?.state, "queuedDL")
        XCTAssertEqual(snapshot.torrents["new"]?.progress, 0)
    }

    private func decode(_ json: String) throws -> MainDataResponse {
        try JSONDecoder().decode(MainDataResponse.self, from: Data(json.utf8))
    }
}
