import Foundation
import QBitAPI

public struct SpeedSample: Identifiable, Sendable {
    public let id = UUID()
    public let date: Date
    public let downloadSpeed: Int64
    public let uploadSpeed: Int64

    public init(date: Date = .now, torrent: Torrent) {
        self.date = date
        downloadSpeed = torrent.downloadSpeed
        uploadSpeed = torrent.uploadSpeed
    }
}
