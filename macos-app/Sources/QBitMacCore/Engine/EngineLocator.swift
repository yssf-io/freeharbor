import Foundation

public struct EngineConfiguration: Sendable {
    public let binaryURL: URL
    public let profileURL: URL
    public let qtPluginURL: URL
    public let port: Int
}

public enum EngineLocatorError: Error, LocalizedError {
    case binaryNotFound([String])
    case qtPluginsNotFound

    public var errorDescription: String? {
        switch self {
        case let .binaryNotFound(paths):
            "qbittorrent-nox was not found. Build it first or set QBT_ENGINE_PATH. Checked: \(paths.joined(separator: ", "))"
        case .qtPluginsNotFound:
            "Qt plugins were not found. Install qtbase with Homebrew or set QBT_QT_PLUGIN_PATH."
        }
    }
}

public struct EngineLocator {
    private let fileManager: FileManager
    private let environment: [String: String]
    private let resourceURL: URL?

    public init(
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        resourceURL: URL? = Bundle.main.resourceURL
    ) {
        self.fileManager = fileManager
        self.environment = environment
        self.resourceURL = resourceURL
    }

    public func locate(profileURL: URL, port: Int) throws -> EngineConfiguration {
        let binary = try locateBinary()
        let plugins = try locateQtPlugins()
        return EngineConfiguration(binaryURL: binary, profileURL: profileURL, qtPluginURL: plugins, port: port)
    }

    private func locateBinary() throws -> URL {
        var candidates: [URL] = []
        if let override = environment["QBT_ENGINE_PATH"], !override.isEmpty {
            candidates.append(URL(fileURLWithPath: override, isDirectory: false))
        }

        let developmentBinary = Self.macosAppDirectory
            .deletingLastPathComponent()
            .appendingPathComponent("build/qbittorrent-nox.app/Contents/MacOS/qbittorrent-nox")
        candidates.append(developmentBinary)

        if let resourceURL {
            candidates.append(resourceURL.appendingPathComponent("qbittorrent-nox"))
        }

        if let match = candidates.first(where: { fileManager.isExecutableFile(atPath: $0.path) }) {
            return match.standardizedFileURL
        }
        throw EngineLocatorError.binaryNotFound(candidates.map(\.path))
    }

    private func locateQtPlugins() throws -> URL {
        var candidates: [URL] = []
        if let override = environment["QBT_QT_PLUGIN_PATH"], !override.isEmpty {
            candidates.append(URL(fileURLWithPath: override, isDirectory: true))
        }
        if let resourceURL {
            candidates.append(resourceURL.appendingPathComponent("plugins", isDirectory: true))
        }
        candidates.append(contentsOf: [
            URL(fileURLWithPath: "/opt/homebrew/opt/qtbase/share/qt/plugins", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/opt/qtbase/share/qt/plugins", isDirectory: true)
        ])

        if let match = candidates.first(where: { fileManager.fileExists(atPath: $0.appendingPathComponent("tls").path) }) {
            return match.standardizedFileURL
        }

        for brew in ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"] where fileManager.isExecutableFile(atPath: brew) {
            guard let prefix = Self.commandOutput(executable: brew, arguments: ["--prefix", "qtbase"])?
                .trimmingCharacters(in: .whitespacesAndNewlines),
                !prefix.isEmpty
            else {
                continue
            }
            let plugins = URL(fileURLWithPath: prefix)
                .appendingPathComponent("share/qt/plugins", isDirectory: true)
            if fileManager.fileExists(atPath: plugins.appendingPathComponent("tls").path) {
                return plugins
            }
        }

        throw EngineLocatorError.qtPluginsNotFound
    }

    private static var macosAppDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Engine
            .deletingLastPathComponent() // QBitMacCore
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // macos-app
    }

    private static func commandOutput(executable: String, arguments: [String]) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        }
        catch {
            return nil
        }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }
}
