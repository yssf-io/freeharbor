import XCTest
@testable import QBitAPI

final class TorrentDetailsTests: XCTestCase {
    func testFileAndTrackerDecoding() throws {
        let files = try JSONDecoder().decode([TorrentFile].self, from: Data("""
        [{"index": 3, "name": "ISO/arch.iso", "size": 9000, "progress": 0.75, "priority": 6}]
        """.utf8))
        XCTAssertEqual(files[0].id, 3)
        XCTAssertEqual(files[0].name, "ISO/arch.iso")
        XCTAssertEqual(files[0].priority, .high)

        let trackers = try JSONDecoder().decode([TorrentTracker].self, from: Data("""
        [{"url": "https://tracker.example/announce", "tier": 0, "status": 2,
          "msg": "", "num_peers": 4, "num_seeds": 3, "num_leeches": 1}]
        """.utf8))
        XCTAssertEqual(trackers[0].statusTitle, "Working")
        XCTAssertEqual(trackers[0].peerCount, 4)
        XCTAssertEqual(trackers[0].seedCount, 3)
        XCTAssertEqual(trackers[0].leecherCount, 1)
    }

    func testPeerDeltaPreservesFieldsAndAppliesRemoval() throws {
        var synchronizer = PeerSynchronizer()
        _ = synchronizer.apply(try decode("""
        {
          "rid": 1,
          "full_update": true,
          "peers": {
            "127.0.0.1:5000": {
              "ip": "127.0.0.1", "port": 5000, "client": "Local Client",
              "progress": 0.5, "dl_speed": 100, "up_speed": 20,
              "downloaded": 1000, "uploaded": 200,
              "country": "Nowhere", "country_code": "nw",
              "connection": "TCP", "flags_desc": "D"
            }
          }
        }
        """))
        let delta = synchronizer.apply(try decode("""
        {
          "rid": 2,
          "peers": {"127.0.0.1:5000": {"progress": 0.75, "dl_speed": 250}}
        }
        """))
        let peer = try XCTUnwrap(delta.peers["127.0.0.1:5000"])
        XCTAssertEqual(peer.client, "Local Client")
        XCTAssertEqual(peer.progress, 0.75)
        XCTAssertEqual(peer.downloadSpeed, 250)
        XCTAssertEqual(peer.uploadSpeed, 20)
        XCTAssertEqual(peer.countryCode, "nw")

        let removed = synchronizer.apply(try decode("""
        {"rid": 3, "peers_removed": ["127.0.0.1:5000"]}
        """))
        XCTAssertTrue(removed.peers.isEmpty)
    }

    func testFullPeerUpdateDropsStaleEndpoints() throws {
        var synchronizer = PeerSynchronizer()
        _ = synchronizer.apply(try decode("""
        {"rid": 1, "full_update": true, "peers": {"old": {"client": "Old"}}}
        """))
        let snapshot = synchronizer.apply(try decode("""
        {"rid": 2, "full_update": true, "peers": {"new": {"client": "New"}}}
        """))
        XCTAssertNil(snapshot.peers["old"])
        XCTAssertEqual(snapshot.peers["new"]?.client, "New")
    }

    private func decode(_ json: String) throws -> PeerResponse {
        try JSONDecoder().decode(PeerResponse.self, from: Data(json.utf8))
    }
}
