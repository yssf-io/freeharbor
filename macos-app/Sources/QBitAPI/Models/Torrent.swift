import Foundation

public struct Torrent: Hashable, Identifiable, Sendable {
    public let hash: String
    public var infoHashV1: String?
    public var infoHashV2: String?
    public var magnetURI: String
    public var name: String
    public var state: String
    public var size: Int64
    public var totalSize: Int64
    public var progress: Double
    public var downloadSpeed: Int64
    public var uploadSpeed: Int64
    public var eta: Int64
    public var ratio: Double
    public var seeds: Int
    public var leechers: Int
    public var downloaded: Int64
    public var uploaded: Int64
    public var completed: Int64
    public var savePath: String
    public var contentPath: String
    public var category: String
    public var tags: [String]

    public var id: String { hash }
    public var peerCount: Int { seeds + leechers }
    public var isStopped: Bool {
        state.hasPrefix("stopped") || state.hasPrefix("paused")
    }

    init(hash: String, patch: TorrentPatch) {
        self.hash = hash
        infoHashV1 = patch.infoHashV1
        infoHashV2 = patch.infoHashV2
        magnetURI = patch.magnetURI ?? ""
        name = patch.name ?? hash
        state = patch.state ?? "unknown"
        size = patch.size ?? 0
        totalSize = patch.totalSize ?? size
        progress = patch.progress ?? 0
        downloadSpeed = patch.downloadSpeed ?? 0
        uploadSpeed = patch.uploadSpeed ?? 0
        eta = patch.eta ?? 0
        ratio = patch.ratio ?? 0
        seeds = patch.seeds ?? 0
        leechers = patch.leechers ?? 0
        downloaded = patch.downloaded ?? 0
        uploaded = patch.uploaded ?? 0
        completed = patch.completed ?? 0
        savePath = patch.savePath ?? ""
        contentPath = patch.contentPath ?? ""
        category = patch.category ?? ""
        tags = Self.parseTags(patch.tags)
    }

    mutating func apply(_ patch: TorrentPatch) {
        infoHashV1 = patch.infoHashV1 ?? infoHashV1
        infoHashV2 = patch.infoHashV2 ?? infoHashV2
        magnetURI = patch.magnetURI ?? magnetURI
        name = patch.name ?? name
        state = patch.state ?? state
        size = patch.size ?? size
        totalSize = patch.totalSize ?? totalSize
        progress = patch.progress ?? progress
        downloadSpeed = patch.downloadSpeed ?? downloadSpeed
        uploadSpeed = patch.uploadSpeed ?? uploadSpeed
        eta = patch.eta ?? eta
        ratio = patch.ratio ?? ratio
        seeds = patch.seeds ?? seeds
        leechers = patch.leechers ?? leechers
        downloaded = patch.downloaded ?? downloaded
        uploaded = patch.uploaded ?? uploaded
        completed = patch.completed ?? completed
        savePath = patch.savePath ?? savePath
        contentPath = patch.contentPath ?? contentPath
        category = patch.category ?? category
        if patch.tags != nil {
            tags = Self.parseTags(patch.tags)
        }
    }

    private static func parseTags(_ value: String?) -> [String] {
        value?.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty } ?? []
    }
}

struct TorrentPatch: Decodable {
    let infoHashV1: String?
    let infoHashV2: String?
    let magnetURI: String?
    let name: String?
    let state: String?
    let size: Int64?
    let totalSize: Int64?
    let progress: Double?
    let downloadSpeed: Int64?
    let uploadSpeed: Int64?
    let eta: Int64?
    let ratio: Double?
    let seeds: Int?
    let leechers: Int?
    let downloaded: Int64?
    let uploaded: Int64?
    let completed: Int64?
    let savePath: String?
    let contentPath: String?
    let category: String?
    let tags: String?

    enum CodingKeys: String, CodingKey {
        case name, state, size, progress, eta, ratio, category, tags
        case infoHashV1 = "infohash_v1"
        case infoHashV2 = "infohash_v2"
        case magnetURI = "magnet_uri"
        case totalSize = "total_size"
        case downloadSpeed = "dlspeed"
        case uploadSpeed = "upspeed"
        case seeds = "num_seeds"
        case leechers = "num_leechs"
        case downloaded, uploaded, completed
        case savePath = "save_path"
        case contentPath = "content_path"
    }
}
