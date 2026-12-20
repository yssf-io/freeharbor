import Foundation

public struct TorrentCategory: Hashable, Sendable {
    public let name: String
    public var savePath: String
}

public struct MainDataSnapshot: Sendable {
    public internal(set) var rid: Int
    public var torrents: [String: Torrent]
    public var serverState: ServerState
    public var categories: [String: TorrentCategory]
    public var tags: Set<String>

    static let empty = MainDataSnapshot(
        rid: 0,
        torrents: [:],
        serverState: .empty,
        categories: [:],
        tags: []
    )
}

struct MainDataResponse: Decodable {
    let rid: Int
    let fullUpdate: Bool?
    let torrents: [String: TorrentPatch]?
    let torrentsRemoved: [String]?
    let serverState: ServerStatePatch?
    let categories: [String: TorrentCategoryPatch]?
    let categoriesRemoved: [String]?
    let tags: [String]?
    let tagsRemoved: [String]?

    enum CodingKeys: String, CodingKey {
        case rid, torrents, categories, tags
        case fullUpdate = "full_update"
        case torrentsRemoved = "torrents_removed"
        case serverState = "server_state"
        case categoriesRemoved = "categories_removed"
        case tagsRemoved = "tags_removed"
    }
}

struct TorrentCategoryPatch: Decodable {
    let name: String?
    let savePath: String?
}

/// Applies qBittorrent's acknowledged-RID diffs to the last complete snapshot.
struct MainDataSynchronizer {
    private(set) var snapshot = MainDataSnapshot.empty

    mutating func reset() {
        snapshot = .empty
    }

    mutating func apply(_ response: MainDataResponse) -> MainDataSnapshot {
        if response.fullUpdate == true {
            snapshot = .empty
        }

        snapshot.rid = response.rid

        if let serverState = response.serverState {
            snapshot.serverState.apply(serverState)
        }

        if let torrents = response.torrents {
            for (hash, patch) in torrents {
                if var torrent = snapshot.torrents[hash] {
                    torrent.apply(patch)
                    snapshot.torrents[hash] = torrent
                }
                else {
                    snapshot.torrents[hash] = Torrent(hash: hash, patch: patch)
                }
            }
        }

        if let removed = response.torrentsRemoved {
            for hash in removed {
                snapshot.torrents.removeValue(forKey: hash)
            }
        }

        if let categories = response.categories {
            for (key, patch) in categories {
                let name = patch.name ?? key
                let savePath = patch.savePath ?? snapshot.categories[key]?.savePath ?? ""
                snapshot.categories[key] = TorrentCategory(name: name, savePath: savePath)
            }
        }

        if let removed = response.categoriesRemoved {
            for name in removed {
                snapshot.categories.removeValue(forKey: name)
            }
        }

        if let tags = response.tags {
            snapshot.tags.formUnion(tags)
        }
        if let removed = response.tagsRemoved {
            snapshot.tags.subtract(removed)
        }

        return snapshot
    }
}
