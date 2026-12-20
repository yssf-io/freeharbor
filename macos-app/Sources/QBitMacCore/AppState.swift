import Combine
import Foundation
import QBitAPI

public enum ConnectionPhase: Equatable, Sendable {
    case stopped
    case startingEngine
    case connecting
    case connected
    case reconnecting
    case failed(String)

    public var title: String {
        switch self {
        case .stopped: "Stopped"
        case .startingEngine: "Starting engine"
        case .connecting: "Connecting"
        case .connected: "Connected"
        case .reconnecting: "Reconnecting"
        case .failed: "Connection failed"
        }
    }
}

@MainActor
public final class AppState: ObservableObject {
    @Published public private(set) var phase: ConnectionPhase = .stopped
    @Published public private(set) var torrents: [Torrent] = []
    @Published public private(set) var serverState: ServerState = .empty
    @Published public private(set) var categories: [QBitAPI.TorrentCategory] = []
    @Published public private(set) var tags: Set<String> = []
    @Published public private(set) var preferences: Preferences?
    @Published public private(set) var catalogEntries: [CatalogEntry] = []
    @Published public private(set) var catalogSource: CatalogSource?
    @Published public private(set) var catalogNotice: String?
    @Published public private(set) var catalogIsLoading = false
    @Published public private(set) var addedCatalogIDs: Set<String> = []
    @Published public private(set) var catalogRemoteURLString: String
    @Published public private(set) var activeServer = "Local Engine"
    @Published public private(set) var lastError: String?

    private var engine: EngineManager?
    private let userDefaults: UserDefaults
    private var catalogGeneration = 0
    private var pendingCatalogIDs: Set<String> = []
    private var hasReceivedMainData = false
    private var speedSamples: [String: [SpeedSample]] = [:]
    private var client: QBitAPIClient?
    private var pollingTask: Task<Void, Never>?
    private var isStarting = false
    private var isShuttingDown = false

    public init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        catalogRemoteURLString = userDefaults.string(forKey: "CatalogRemoteURL")
            ?? CatalogService.defaultRemoteURL.absoluteString
        addedCatalogIDs = Set(userDefaults.stringArray(forKey: "AddedCatalogIDs") ?? [])
    }

    public func start() async {
        guard !isStarting, pollingTask == nil, !isShuttingDown else {
            return
        }
        isStarting = true
        phase = .startingEngine
        lastError = nil

        do {
            if engine == nil {
                engine = try EngineManager()
                engine?.onUnexpectedTermination = { [weak self] message in
                    self?.pollingTask?.cancel()
                    self?.phase = .failed(message)
                    self?.lastError = message
                }
            }
            guard let engine else {
                throw EngineManagerError.startupTimedOut("The engine manager could not be created.")
            }
            let connection = try await engine.start()
            let client = QBitAPIClient(connection: connection)
            self.client = client
            phase = .connecting
            isStarting = false
            pollingTask = Task { [weak self] in
                await self?.poll(client: client)
            }
        }
        catch {
            isStarting = false
            let message = error.localizedDescription
            phase = .failed(message)
            lastError = message
        }
    }

    public func shutdown() async {
        guard !isShuttingDown else {
            return
        }
        isShuttingDown = true
        pollingTask?.cancel()
        pollingTask = nil
        client = nil
        // Do not wait indefinitely for an in-flight URLSession request before stopping the engine.
        await engine?.stop()
        phase = .stopped
        torrents = []
        serverState = .empty
        categories = []
        tags = []
        preferences = nil
        speedSamples = [:]
        pendingCatalogIDs = []
        hasReceivedMainData = false
    }

    public func addTorrent(
        url: String,
        savePath: String? = nil,
        category: String? = nil,
        tags: [String] = [],
        stopped: Bool = false
    ) async throws {
        guard let client else {
            throw AppStateError.notConnected
        }
        guard !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppStateError.emptyTorrentSource
        }
        try await client.addTorrent(url: url, savePath: savePath, category: category, tags: tags, stopped: stopped)
        lastError = nil
    }

    public func addTorrent(
        fileURL: URL,
        savePath: String? = nil,
        category: String? = nil,
        tags: [String] = [],
        stopped: Bool = false
    ) async throws {
        guard let client else {
            throw AppStateError.notConnected
        }
        let accessing = fileURL.startAccessingSecurityScopedResource()
        defer {
            if accessing {
                fileURL.stopAccessingSecurityScopedResource()
            }
        }
        try await client.addTorrent(fileURL: fileURL, savePath: savePath, category: category, tags: tags, stopped: stopped)
        lastError = nil
    }

    public func speedHistory(for hash: String) -> [SpeedSample] {
        speedSamples[hash] ?? []
    }

    public func loadCatalog() async {
        catalogGeneration += 1
        let generation = catalogGeneration
        catalogIsLoading = true
        defer {
            if generation == catalogGeneration {
                catalogIsLoading = false
            }
        }

        let remoteURL = URL(string: catalogRemoteURLString) ?? CatalogService.defaultRemoteURL
        let service = CatalogService(remoteURL: remoteURL)
        do {
            let result: CatalogLoadResult
            if catalogRemoteURLString == CatalogService.defaultRemoteURL.absoluteString {
                result = try service.loadBundledCatalog()
            }
            else {
                result = try await service.loadCatalog()
            }
            guard generation == catalogGeneration else {
                return
            }
            catalogEntries = result.entries
            pendingCatalogIDs.formIntersection(result.entries.map(\.id))
            catalogSource = result.source
            catalogNotice = result.notice
        }
        catch {
            guard generation == catalogGeneration else {
                return
            }
            catalogNotice = error.localizedDescription
        }
    }

    public func updateCatalogRemoteURL(_ value: String) async throws {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil
        else {
            throw AppStateError.invalidCatalogURL
        }
        userDefaults.set(trimmed, forKey: "CatalogRemoteURL")
        catalogRemoteURLString = trimmed
        await loadCatalog()
    }

    public func downloadCatalogEntry(_ entry: CatalogEntry) async throws {
        guard !isCatalogEntryPresent(entry) else {
            return
        }
        try await addTorrent(
            url: entry.magnetOrTorrentUrl,
            category: entry.category,
            tags: entry.tags + ["Explore"]
        )
        addedCatalogIDs.insert(entry.id)
        pendingCatalogIDs.insert(entry.id)
        userDefaults.set(addedCatalogIDs.sorted(), forKey: "AddedCatalogIDs")
    }

    public func isCatalogEntryPresent(_ entry: CatalogEntry) -> Bool {
        if torrentHash(for: entry) != nil || pendingCatalogIDs.contains(entry.id) {
            return true
        }
        if entry.normalizedInfoHash != nil, hasReceivedMainData {
            return false
        }
        return addedCatalogIDs.contains(entry.id)
    }

    public func torrentHash(for entry: CatalogEntry) -> String? {
        torrents.first { torrent in
            let hashes = Set([torrent.hash, torrent.infoHashV1, torrent.infoHashV2].compactMap { $0 })
            return CatalogPresence.contains(entry, in: hashes)
        }?.hash
    }

    public func refreshPreferences() async throws {
        guard let client else {
            throw AppStateError.notConnected
        }
        preferences = try await client.preferences()
    }

    public func updatePreferences(_ update: PreferenceUpdate) async throws {
        guard let client else {
            throw AppStateError.notConnected
        }
        try await client.setPreferences(update)
        try await refreshPreferences()
    }

    public func torrentFiles(hash: String) async throws -> [TorrentFile] {
        guard let client else {
            throw AppStateError.notConnected
        }
        return try await client.torrentFiles(hash: hash)
    }

    public func torrentTrackers(hash: String) async throws -> [TorrentTracker] {
        guard let client else {
            throw AppStateError.notConnected
        }
        return try await client.torrentTrackers(hash: hash)
    }

    public func torrentPeers(hash: String) async throws -> PeerSnapshot {
        guard let client else {
            throw AppStateError.notConnected
        }
        return try await client.torrentPeers(hash: hash)
    }

    public func setFilePriority(hash: String, fileIDs: [Int], priority: TorrentFilePriority) async throws {
        guard let client else {
            throw AppStateError.notConnected
        }
        try await client.setFilePriority(hash: hash, fileIDs: fileIDs, priority: priority)
    }

    public func setStopped(_ stopped: Bool, torrent: Torrent) async {
        guard let client else {
            return
        }
        do {
            if stopped {
                try await client.stopTorrents(hashes: [torrent.hash])
            }
            else {
                try await client.startTorrents(hashes: [torrent.hash])
            }
            lastError = nil
        }
        catch {
            lastError = error.localizedDescription
        }
    }

    public func forceRecheck(_ torrent: Torrent) async {
        guard let client else {
            lastError = AppStateError.notConnected.localizedDescription
            return
        }
        do {
            try await client.recheckTorrents(hashes: [torrent.hash])
            lastError = nil
        }
        catch {
            lastError = error.localizedDescription
        }
    }

    public func delete(_ torrent: Torrent, deleteFiles: Bool = false) async {
        guard let client else {
            return
        }
        do {
            try await client.deleteTorrents(hashes: [torrent.hash], deleteFiles: deleteFiles)
            lastError = nil
        }
        catch {
            lastError = error.localizedDescription
        }
    }

    private func poll(client: QBitAPIClient) async {
        defer { pollingTask = nil }
        var shouldLogin = true
        var retryDelay = 1.0

        while !Task.isCancelled {
            do {
                if shouldLogin {
                    try await client.login()
                    shouldLogin = false
                }
                let snapshot = try await client.syncMainData()
                apply(snapshot)
                if preferences == nil {
                    try? await refreshPreferences()
                }
                phase = .connected
                lastError = nil
                retryDelay = 1
                try await Task.sleep(for: .milliseconds(1_000))
            }
            catch is CancellationError {
                break
            }
            catch {
                guard !Task.isCancelled else {
                    break
                }
                if case QBitAPIError.authenticationFailed = error {
                    let message = error.localizedDescription
                    phase = .failed(message)
                    lastError = message
                    break
                }
                guard engine?.isRunning == true else {
                    let message = lastError ?? "The local engine is not running."
                    phase = .failed(message)
                    lastError = message
                    break
                }

                phase = .reconnecting
                lastError = error.localizedDescription
                shouldLogin = true
                await client.resetSync()
                do {
                    try await Task.sleep(for: .seconds(retryDelay))
                    retryDelay = min(retryDelay * 2, 10)
                }
                catch {
                    break
                }
            }
        }
    }

    private func apply(_ snapshot: MainDataSnapshot) {
        torrents = snapshot.torrents.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        serverState = snapshot.serverState
        categories = snapshot.categories.values.sorted { $0.name < $1.name }
        tags = snapshot.tags
        hasReceivedMainData = true
        for entry in catalogEntries where torrentHash(for: entry) != nil {
            pendingCatalogIDs.remove(entry.id)
        }

        let now = Date.now
        let activeHashes = Set(snapshot.torrents.keys)
        speedSamples = speedSamples.filter { activeHashes.contains($0.key) }
        for torrent in snapshot.torrents.values {
            var samples = speedSamples[torrent.hash] ?? []
            samples.append(SpeedSample(date: now, torrent: torrent))
            if samples.count > 60 {
                samples.removeFirst(samples.count - 60)
            }
            speedSamples[torrent.hash] = samples
        }
    }
}

public enum AppStateError: Error, LocalizedError {
    case notConnected
    case emptyTorrentSource
    case invalidCatalogURL

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            "FreeHarbor's local engine is not connected yet. Try again when the status changes to Connected."
        case .emptyTorrentSource:
            "Enter a magnet link or torrent URL, or choose a .torrent file."
        case .invalidCatalogURL:
            "Enter a valid HTTP or HTTPS catalog URL."
        }
    }
}
