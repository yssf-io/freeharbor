import Foundation
import QBitMacCore

@MainActor
enum Format {
    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.includesUnit = true
        formatter.isAdaptive = true
        return formatter
    }()

    static func bytes(_ value: Int64) -> String {
        byteFormatter.string(fromByteCount: max(0, value))
    }

    static func speed(_ value: Int64) -> String {
        SpeedFormatter.string(fromBytesPerSecond: value)
    }

    static func eta(_ value: Int64) -> String {
        guard value > 0, value < 8_640_000 else {
            return "—"
        }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = value >= 3600 ? [.hour, .minute] : [.minute, .second]
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 2
        return formatter.string(from: TimeInterval(value)) ?? "—"
    }

    static func state(_ value: String) -> String {
        switch value {
        case "downloading": "Downloading"
        case "stalledDL": "Stalled"
        case "metaDL": "Metadata"
        case "forcedDL": "Downloading"
        case "queuedDL": "Queued"
        case "stoppedDL", "pausedDL": "Paused"
        case "uploading", "forcedUP": "Seeding"
        case "stalledUP": "Seeding · Idle"
        case "queuedUP": "Queued to seed"
        case "stoppedUP", "pausedUP": "Completed"
        case "checkingDL", "checkingUP", "checkingResumeData": "Checking"
        case "moving": "Moving"
        case "error": "Error"
        case "missingFiles": "Missing files"
        default: "Unknown"
        }
    }
}
