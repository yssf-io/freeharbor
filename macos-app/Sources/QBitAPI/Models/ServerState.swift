import Foundation

public struct ServerState: Hashable, Sendable {
    public var connectionStatus: String
    public var dhtNodes: Int
    public var downloadSpeed: Int64
    public var uploadSpeed: Int64
    public var downloaded: Int64
    public var uploaded: Int64
    public var downloadRateLimit: Int64
    public var uploadRateLimit: Int64
    public var freeSpaceOnDisk: Int64
    public var refreshInterval: Int

    public static let empty = ServerState(
        connectionStatus: "disconnected",
        dhtNodes: 0,
        downloadSpeed: 0,
        uploadSpeed: 0,
        downloaded: 0,
        uploaded: 0,
        downloadRateLimit: 0,
        uploadRateLimit: 0,
        freeSpaceOnDisk: 0,
        refreshInterval: 1500
    )

    mutating func apply(_ patch: ServerStatePatch) {
        connectionStatus = patch.connectionStatus ?? connectionStatus
        dhtNodes = patch.dhtNodes ?? dhtNodes
        downloadSpeed = patch.downloadSpeed ?? downloadSpeed
        uploadSpeed = patch.uploadSpeed ?? uploadSpeed
        downloaded = patch.downloaded ?? downloaded
        uploaded = patch.uploaded ?? uploaded
        downloadRateLimit = patch.downloadRateLimit ?? downloadRateLimit
        uploadRateLimit = patch.uploadRateLimit ?? uploadRateLimit
        freeSpaceOnDisk = patch.freeSpaceOnDisk ?? freeSpaceOnDisk
        refreshInterval = patch.refreshInterval ?? refreshInterval
    }
}

struct ServerStatePatch: Decodable {
    let connectionStatus: String?
    let dhtNodes: Int?
    let downloadSpeed: Int64?
    let uploadSpeed: Int64?
    let downloaded: Int64?
    let uploaded: Int64?
    let downloadRateLimit: Int64?
    let uploadRateLimit: Int64?
    let freeSpaceOnDisk: Int64?
    let refreshInterval: Int?

    enum CodingKeys: String, CodingKey {
        case connectionStatus = "connection_status"
        case dhtNodes = "dht_nodes"
        case downloadSpeed = "dl_info_speed"
        case uploadSpeed = "up_info_speed"
        case downloaded = "dl_info_data"
        case uploaded = "up_info_data"
        case downloadRateLimit = "dl_rate_limit"
        case uploadRateLimit = "up_rate_limit"
        case freeSpaceOnDisk = "free_space_on_disk"
        case refreshInterval = "refresh_interval"
    }
}
