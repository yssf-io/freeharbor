import Darwin
import Foundation
import QBitAPI

public enum EngineState: String, Sendable {
    case stopped
    case starting
    case running
    case stopping
    case failed
}

public enum EngineManagerError: Error, LocalizedError {
    case startupTimedOut(String)
    case engineExited(Int32, String)
    case terminationTimedOut

    public var errorDescription: String? {
        switch self {
        case let .startupTimedOut(log):
            "The engine did not provide its session password in time. \(log)"
        case let .engineExited(status, log):
            "The engine exited with status \(status). \(log)"
        case .terminationTimedOut:
            "The engine did not exit after SIGKILL."
        }
    }
}

private struct EnginePIDFile: Codable {
    let pid: Int32
    let profilePath: String
}

@MainActor
public final class EngineManager {
    public private(set) var state: EngineState = .stopped
    public var onUnexpectedTermination: ((String) -> Void)?

    private let profileURL: URL
    private let locator: EngineLocator
    private let fileManager: FileManager
    private var process: Process?
    private var activeConnection: ServerConnection?
    private var generatedPassword: String?
    private var generatedUsername = "admin"
    private var outputBuffer = ""
    private var recentLines: [String] = []
    private var isStopping = false

    public init(
        profileURL: URL? = nil,
        locator: EngineLocator = EngineLocator(),
        fileManager: FileManager = .default
    ) throws {
        if let profileURL {
            self.profileURL = profileURL
        }
        else if let profileOverride = ProcessInfo.processInfo.environment["QBT_PROFILE_PATH"], !profileOverride.isEmpty {
            self.profileURL = URL(fileURLWithPath: profileOverride, isDirectory: true)
        }
        else {
            let applicationSupport = try fileManager.url(
                for: .applicationSupportDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
            let freeHarborProfile = applicationSupport.appendingPathComponent("FreeHarbor/qbt-profile", isDirectory: true)
            let legacyProfile = applicationSupport.appendingPathComponent("QBitMac/qbt-profile", isDirectory: true)
            Self.migrateLegacyProfileIfNeeded(from: legacyProfile, to: freeHarborProfile, fileManager: fileManager)
            self.profileURL = freeHarborProfile
        }
        self.locator = locator
        self.fileManager = fileManager
    }

    @discardableResult
    public static func migrateLegacyProfileIfNeeded(
        from legacyProfileURL: URL,
        to targetProfileURL: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        guard !fileManager.fileExists(atPath: targetProfileURL.path),
              fileManager.fileExists(atPath: legacyProfileURL.path)
        else {
            return false
        }
        do {
            try fileManager.createDirectory(
                at: targetProfileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try fileManager.moveItem(at: legacyProfileURL, to: targetProfileURL)
            try? fileManager.removeItem(at: targetProfileURL.appendingPathComponent("native-engine.pid"))
            return true
        }
        catch {
            return false
        }
    }

    public var isRunning: Bool {
        process?.isRunning == true
    }

    public func start() async throws -> ServerConnection {
        if let activeConnection, isRunning {
            return activeConnection
        }

        state = .starting
        generatedPassword = nil
        generatedUsername = "admin"
        outputBuffer = ""
        recentLines = []
        isStopping = false

        do {
            try await cleanUpOrphan()
            let port = try LocalPort.availableLoopbackPort()
            let configuration = try locator.locate(profileURL: profileURL, port: port)
            try prepareProfile()

            let process = Process()
            let standardOutput = Pipe()
            let standardError = Pipe()
            process.executableURL = configuration.binaryURL
            process.arguments = [
                "--profile=\(configuration.profileURL.path)",
                "--confirm-legal-notice",
                "--webui-port=\(configuration.port)"
            ]
            var environment = ProcessInfo.processInfo.environment
            environment["QT_PLUGIN_PATH"] = configuration.qtPluginURL.path
            environment["LANG"] = "C"
            environment["LC_ALL"] = "C"
            process.environment = environment
            process.standardOutput = standardOutput
            process.standardError = standardError
            process.terminationHandler = { [weak self] process in
                Task { @MainActor [weak self] in
                    self?.engineDidExit(process)
                }
            }

            standardOutput.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                }
                Task { @MainActor [weak self] in
                    self?.consume(data)
                }
            }
            standardError.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                }
                Task { @MainActor [weak self] in
                    self?.consume(data)
                }
            }

            self.process = process
            try process.run()
            try writePIDFile(process.processIdentifier)

            for _ in 0..<300 {
                try Task.checkCancellation()
                if let generatedPassword {
                    let connection = ServerConnection.localhost(
                        port: configuration.port,
                        username: generatedUsername,
                        password: generatedPassword
                    )
                    activeConnection = connection
                    state = .running
                    return connection
                }
                guard process.isRunning else {
                    throw EngineManagerError.engineExited(process.terminationStatus, redactedLog())
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            throw EngineManagerError.startupTimedOut(redactedLog())
        }
        catch {
            await stop()
            state = .failed
            throw error
        }
    }

    public func stop() async {
        guard let process else {
            state = .stopped
            activeConnection = nil
            return
        }

        isStopping = true
        state = .stopping
        if process.isRunning {
            process.terminate()
            for _ in 0..<50 where process.isRunning {
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            for _ in 0..<20 where process.isRunning {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }

        process.terminationHandler = nil
        for pipe in [process.standardOutput as? Pipe, process.standardError as? Pipe] {
            pipe?.fileHandleForReading.readabilityHandler = nil
            try? pipe?.fileHandleForReading.close()
        }
        self.process = nil
        activeConnection = nil
        generatedPassword = nil
        isStopping = false
        try? fileManager.removeItem(at: pidFileURL)
        state = .stopped
        // Drain output callbacks that were already enqueued before the handlers were removed.
        await Task.yield()
    }

    private var pidFileURL: URL {
        profileURL.appendingPathComponent("native-engine.pid")
    }

    private func prepareProfile() throws {
        try Self.prepareProfileConfiguration(
            at: profileURL,
            defaultSavePath: defaultDownloadsPath(),
            fileManager: fileManager
        )
    }

    private func defaultDownloadsPath() -> String {
        if let downloads = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            return downloads.path
        }
        return fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads", isDirectory: true)
            .path
    }

    public static func prepareProfileConfiguration(
        at profileURL: URL,
        defaultSavePath: String,
        fileManager: FileManager = .default
    ) throws {
        let configDirectory = profileURL.appendingPathComponent("qBittorrent/config", isDirectory: true)
        try fileManager.createDirectory(at: configDirectory, withIntermediateDirectories: true)
        let configURL = configDirectory.appendingPathComponent("qBittorrent.ini")
        let defaults = """
        [BitTorrent]
        Session\\DefaultSavePath=\(defaultSavePath)

        [WebUI]
        Address=127.0.0.1
        LocalHostAuth=true
        UseUPnP=false

        """
        if !fileManager.fileExists(atPath: configURL.path) {
            try defaults.write(to: configURL, atomically: true, encoding: .utf8)
        }
        else {
            var contents = try String(contentsOf: configURL, encoding: .utf8)
            if shouldApplyDefaultSavePath(in: contents, profileURL: profileURL) {
                contents = setting("Session\\DefaultSavePath", to: defaultSavePath, group: "BitTorrent", in: contents)
            }
            contents = setting("Address", to: "127.0.0.1", group: "WebUI", in: contents)
            contents = setting("LocalHostAuth", to: "true", group: "WebUI", in: contents)
            contents = setting("UseUPnP", to: "false", group: "WebUI", in: contents)
            try contents.write(to: configURL, atomically: true, encoding: .utf8)
        }
    }

    private static func shouldApplyDefaultSavePath(in contents: String, profileURL: URL) -> Bool {
        guard let rawValue = value(forKey: "Session\\DefaultSavePath", group: "BitTorrent", in: contents) else {
            return true
        }
        let normalized = rawValue
            .trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
            .replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
        if normalized.isEmpty {
            return true
        }
        let profileDownloads = profileURL
            .appendingPathComponent("qBittorrent/downloads", isDirectory: true)
            .standardizedFileURL
            .path
        if normalized == profileDownloads {
            return true
        }
        return normalized.hasSuffix("/QBitMac/qbt-profile/qBittorrent/downloads")
            || normalized.hasSuffix("/FreeHarbor/qbt-profile/qBittorrent/downloads")
    }

    private static func value(forKey key: String, group: String, in contents: String) -> String? {
        let lines = contents.components(separatedBy: .newlines)
        let header = "[\(group)]"
        guard let groupStart = lines.firstIndex(of: header) else {
            return nil
        }
        let groupEnd = lines[(groupStart + 1)...].firstIndex(where: { $0.hasPrefix("[") && $0.hasSuffix("]") }) ?? lines.endIndex
        let prefix = "\(key)="
        guard let line = lines[(groupStart + 1)..<groupEnd].first(where: { $0.hasPrefix(prefix) }) else {
            return nil
        }
        return String(line.dropFirst(prefix.count))
    }

    private static func setting(_ key: String, to value: String, group: String, in contents: String) -> String {
        var lines = contents.components(separatedBy: .newlines)
        let entry = "\(key)=\(value)"
        let header = "[\(group)]"
        guard let groupStart = lines.firstIndex(of: header) else {
            lines.append(contentsOf: ["", header, entry])
            return lines.joined(separator: "\n")
        }
        let groupEnd = lines[(groupStart + 1)...].firstIndex(where: { $0.hasPrefix("[") && $0.hasSuffix("]") }) ?? lines.endIndex
        let indices = lines[groupStart..<groupEnd].indices.filter { lines[$0].hasPrefix("\(key)=") }
        if let first = indices.first {
            lines[first] = entry
            for index in indices.dropFirst().reversed() {
                lines.remove(at: index)
            }
        }
        else {
            lines.insert(entry, at: groupStart + 1)
        }
        return lines.joined(separator: "\n")
    }

    private func consume(_ data: Data) {
        guard !data.isEmpty else {
            return
        }
        outputBuffer.append(String(decoding: data, as: UTF8.self))
        while let newline = outputBuffer.firstIndex(of: "\n") {
            let line = String(outputBuffer[..<newline]).trimmingCharacters(in: .whitespacesAndNewlines)
            outputBuffer.removeSubrange(...newline)
            processLine(line)
        }
        if outputBuffer.count > 16_384 {
            outputBuffer = String(outputBuffer.suffix(16_384))
        }
    }

    private func processLine(_ line: String) {
        guard !line.isEmpty else {
            return
        }

        if let password = capture(after: "temporary password is provided for this session:", in: line) {
            generatedPassword = password
            recentLines.append(line.replacingOccurrences(of: password, with: "<redacted>"))
        }
        else {
            recentLines.append(line)
        }
        if let username = capture(after: "administrator username is:", in: line) {
            generatedUsername = username
        }
        if recentLines.count > 40 {
            recentLines.removeFirst(recentLines.count - 40)
        }
    }

    private func capture(after marker: String, in line: String) -> String? {
        guard let range = line.range(of: marker, options: .caseInsensitive) else {
            return nil
        }
        let value = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
        return value.split(whereSeparator: \.isWhitespace).first.map(String.init)
    }

    private func redactedLog() -> String {
        var log = recentLines.joined(separator: " | ")
        if let generatedPassword {
            log = log.replacingOccurrences(of: generatedPassword, with: "<redacted>")
        }
        return log
    }

    private func engineDidExit(_ exitedProcess: Process) {
        guard process === exitedProcess else {
            return
        }
        let message = "Engine exited with status \(exitedProcess.terminationStatus). \(redactedLog())"
        activeConnection = nil
        if !isStopping {
            state = .failed
            onUnexpectedTermination?(message)
        }
    }

    private func writePIDFile(_ pid: Int32) throws {
        let record = EnginePIDFile(pid: pid, profilePath: profileURL.path)
        let data = try JSONEncoder().encode(record)
        try data.write(to: pidFileURL, options: .atomic)
    }

    private func cleanUpOrphan() async throws {
        guard let data = try? Data(contentsOf: pidFileURL),
              let record = try? JSONDecoder().decode(EnginePIDFile.self, from: data)
        else {
            try? fileManager.removeItem(at: pidFileURL)
            return
        }

        guard record.profilePath == profileURL.path,
              record.pid != ProcessInfo.processInfo.processIdentifier,
              kill(record.pid, 0) == 0
        else {
            try? fileManager.removeItem(at: pidFileURL)
            return
        }

        guard let command = commandLine(pid: record.pid),
              command.contains("qbittorrent-nox"),
              command.contains("--profile=\(profileURL.path)")
        else {
            // A stale PID may have been reused by an unrelated process. Never terminate it.
            try? fileManager.removeItem(at: pidFileURL)
            return
        }

        kill(record.pid, SIGTERM)
        for _ in 0..<30 where kill(record.pid, 0) == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        if kill(record.pid, 0) == 0 {
            kill(record.pid, SIGKILL)
        }
        try? fileManager.removeItem(at: pidFileURL)
    }

    private func commandLine(pid: Int32) -> String? {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-p", String(pid), "-o", "command="]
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
        return String(decoding: data, as: UTF8.self)
    }
}
