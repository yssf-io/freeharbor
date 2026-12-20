import Foundation

public enum TorrentFilePriority: Int, Codable, CaseIterable, Sendable {
    case mixed = -1
    case ignored = 0
    case normal = 1
    case high = 6
    case maximum = 7

    public var title: String {
        switch self {
        case .mixed: "Mixed"
        case .ignored: "Don't Download"
        case .normal: "Normal"
        case .high: "High"
        case .maximum: "Maximum"
        }
    }
}

public struct TorrentFile: Decodable, Hashable, Identifiable, Sendable {
    public let index: Int
    public let name: String
    public let size: Int64
    public let progress: Double
    public let priority: TorrentFilePriority

    public var id: Int { index }
}

public struct TorrentTracker: Decodable, Hashable, Identifiable, Sendable {
    public let url: String
    public let tier: Int
    public let status: Int
    public let message: String
    public let peerCount: Int
    public let seedCount: Int
    public let leecherCount: Int

    public var id: String { url }

    public var statusTitle: String {
        switch status {
        case 0: "Disabled"
        case 1: "Not contacted"
        case 2: "Working"
        case 3: "Updating"
        case 4: "Not working"
        case 5: "Tracker error"
        case 6: "Unreachable"
        default: "Unknown"
        }
    }

    enum CodingKeys: String, CodingKey {
        case url, tier, status
        case message = "msg"
        case peerCount = "num_peers"
        case seedCount = "num_seeds"
        case leecherCount = "num_leeches"
    }
}

public struct TorrentPeer: Hashable, Identifiable, Sendable {
    public let endpoint: String
    public var address: String
    public var port: Int
    public var client: String
    public var progress: Double
    public var downloadSpeed: Int64
    public var uploadSpeed: Int64
    public var downloaded: Int64
    public var uploaded: Int64
    public var country: String
    public var countryCode: String
    public var connection: String
    public var flagsDescription: String

    public var id: String { endpoint }

    init(endpoint: String, patch: PeerPatch) {
        self.endpoint = endpoint
        address = patch.address ?? endpoint
        port = patch.port ?? 0
        client = patch.client ?? "Unknown client"
        progress = patch.progress ?? 0
        downloadSpeed = patch.downloadSpeed ?? 0
        uploadSpeed = patch.uploadSpeed ?? 0
        downloaded = patch.downloaded ?? 0
        uploaded = patch.uploaded ?? 0
        country = patch.country ?? ""
        countryCode = patch.countryCode ?? ""
        connection = patch.connection ?? ""
        flagsDescription = patch.flagsDescription ?? ""
    }

    mutating func apply(_ patch: PeerPatch) {
        address = patch.address ?? address
        port = patch.port ?? port
        client = patch.client ?? client
        progress = patch.progress ?? progress
        downloadSpeed = patch.downloadSpeed ?? downloadSpeed
        uploadSpeed = patch.uploadSpeed ?? uploadSpeed
        downloaded = patch.downloaded ?? downloaded
        uploaded = patch.uploaded ?? uploaded
        country = patch.country ?? country
        countryCode = patch.countryCode ?? countryCode
        connection = patch.connection ?? connection
        flagsDescription = patch.flagsDescription ?? flagsDescription
    }
}

public struct PeerSnapshot: Sendable {
    public internal(set) var rid: Int
    public var peers: [String: TorrentPeer]

    static let empty = PeerSnapshot(rid: 0, peers: [:])
}

struct PeerPatch: Decodable {
    let address: String?
    let port: Int?
    let client: String?
    let progress: Double?
    let downloadSpeed: Int64?
    let uploadSpeed: Int64?
    let downloaded: Int64?
    let uploaded: Int64?
    let country: String?
    let countryCode: String?
    let connection: String?
    let flagsDescription: String?

    enum CodingKeys: String, CodingKey {
        case address = "ip"
        case port, client, progress, country, connection
        case downloadSpeed = "dl_speed"
        case uploadSpeed = "up_speed"
        case downloaded, uploaded
        case countryCode = "country_code"
        case flagsDescription = "flags_desc"
    }
}

struct PeerResponse: Decodable {
    let rid: Int
    let fullUpdate: Bool?
    let peers: [String: PeerPatch]?
    let peersRemoved: [String]?

    enum CodingKeys: String, CodingKey {
        case rid, peers
        case fullUpdate = "full_update"
        case peersRemoved = "peers_removed"
    }
}

struct PeerSynchronizer {
    private(set) var snapshot = PeerSnapshot.empty

    mutating func reset() {
        snapshot = .empty
    }

    mutating func apply(_ response: PeerResponse) -> PeerSnapshot {
        if response.fullUpdate == true {
            snapshot.peers = [:]
        }
        snapshot.rid = response.rid

        if let peers = response.peers {
            for (endpoint, patch) in peers {
                if var peer = snapshot.peers[endpoint] {
                    peer.apply(patch)
                    snapshot.peers[endpoint] = peer
                }
                else {
                    snapshot.peers[endpoint] = TorrentPeer(endpoint: endpoint, patch: patch)
                }
            }
        }
        if let removed = response.peersRemoved {
            for endpoint in removed {
                snapshot.peers.removeValue(forKey: endpoint)
            }
        }
        return snapshot
    }
}
