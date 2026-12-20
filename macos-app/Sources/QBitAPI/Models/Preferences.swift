import Foundation

/// The preference fields used by the native client. Unknown server fields are ignored.
public struct Preferences: Decodable, Hashable, Sendable {
    public let savePath: String
    public let downloadLimit: Int64
    public let uploadLimit: Int64
    public let listenPort: Int
    public let maximumRatio: Double
    public let maximumRatioEnabled: Bool
    public let maximumSeedingTime: Int
    public let maximumSeedingTimeEnabled: Bool

    enum CodingKeys: String, CodingKey {
        case savePath = "save_path"
        case downloadLimit = "dl_limit"
        case uploadLimit = "up_limit"
        case listenPort = "listen_port"
        case maximumRatio = "max_ratio"
        case maximumRatioEnabled = "max_ratio_enabled"
        case maximumSeedingTime = "max_seeding_time"
        case maximumSeedingTimeEnabled = "max_seeding_time_enabled"
    }
}

public struct PreferenceUpdate: Encodable, Sendable {
    public let savePath: String
    public let downloadLimit: Int64
    public let uploadLimit: Int64
    public let listenPort: Int
    public let maximumRatio: Double
    public let maximumRatioEnabled: Bool
    public let maximumSeedingTime: Int
    public let maximumSeedingTimeEnabled: Bool

    public init(
        savePath: String,
        downloadLimit: Int64,
        uploadLimit: Int64,
        listenPort: Int,
        maximumRatio: Double,
        maximumRatioEnabled: Bool,
        maximumSeedingTime: Int,
        maximumSeedingTimeEnabled: Bool
    ) {
        self.savePath = savePath
        self.downloadLimit = downloadLimit
        self.uploadLimit = uploadLimit
        self.listenPort = listenPort
        self.maximumRatio = maximumRatio
        self.maximumRatioEnabled = maximumRatioEnabled
        self.maximumSeedingTime = maximumSeedingTime
        self.maximumSeedingTimeEnabled = maximumSeedingTimeEnabled
    }

    enum CodingKeys: String, CodingKey {
        case savePath = "save_path"
        case downloadLimit = "dl_limit"
        case uploadLimit = "up_limit"
        case listenPort = "listen_port"
        case maximumRatio = "max_ratio"
        case maximumRatioEnabled = "max_ratio_enabled"
        case maximumSeedingTime = "max_seeding_time"
        case maximumSeedingTimeEnabled = "max_seeding_time_enabled"
    }
}
