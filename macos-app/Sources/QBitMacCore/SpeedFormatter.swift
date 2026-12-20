import Foundation

public enum SpeedFormatter {
    public static func string(fromBytesPerSecond value: Int64) -> String {
        let bytes = max(0, value)
        if bytes == 0 {
            return "0 KB/s"
        }
        if bytes < 1_000 {
            return "\(bytes) B/s"
        }
        if bytes < 1_000_000 {
            return String(format: "%.0f KB/s", locale: posixLocale, Double(bytes) / 1_000)
        }
        if bytes < 1_000_000_000 {
            return String(format: "%.1f MB/s", locale: posixLocale, Double(bytes) / 1_000_000)
        }
        return String(format: "%.1f GB/s", locale: posixLocale, Double(bytes) / 1_000_000_000)
    }

    public static func string(fromByteCount value: Int64) -> String {
        let bytes = max(0, value)
        if bytes == 0 {
            return "0 B"
        }
        if bytes < 1_000 {
            return "\(bytes) B"
        }
        if bytes < 1_000_000 {
            return String(format: "%.0f KB", locale: posixLocale, Double(bytes) / 1_000)
        }
        if bytes < 1_000_000_000 {
            return String(format: "%.1f MB", locale: posixLocale, Double(bytes) / 1_000_000)
        }
        if bytes < 1_000_000_000_000 {
            return String(format: "%.2f GB", locale: posixLocale, Double(bytes) / 1_000_000_000)
        }
        return String(format: "%.2f TB", locale: posixLocale, Double(bytes) / 1_000_000_000_000)
    }

    private static let posixLocale = Locale(identifier: "en_US_POSIX")
}
