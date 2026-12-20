import Foundation

enum CatalogPresence {
    static func contains(_ entry: CatalogEntry, in torrentHashes: Set<String>) -> Bool {
        guard let expectedHash = entry.normalizedInfoHash?.lowercased() else {
            return false
        }
        return torrentHashes.contains { $0.lowercased() == expectedHash }
    }
}
