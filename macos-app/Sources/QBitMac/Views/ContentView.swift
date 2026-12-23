import QBitAPI
import QBitMacCore
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Binding var openEvent: ExternalOpenEvent?
    @EnvironmentObject private var model: AppState
    @State private var sidebarSelection: SidebarItem? = .status(.all)
    @State private var selectedHash: String?
    @State private var showInspector = true
    @State private var addRequest: AddTorrentRequest?
    @State private var queuedAddRequests: [AddTorrentRequest] = []
    @State private var isDropTargeted = false
    @State private var torrentPendingDeletion: Torrent?
    @State private var torrentPendingFileDeletion: Torrent?

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $sidebarSelection)
        } detail: {
            detailContent
                .navigationTitle("FreeHarbor")
                .navigationSubtitle(contentTitle)
                .toolbar {
                    ToolbarItemGroup(placement: .primaryAction) {
                        if isExplore {
                            Button {
                                Task { await model.loadCatalog() }
                            } label: {
                                Label("Refresh Catalog", systemImage: "arrow.clockwise")
                            }
                            .disabled(model.catalogIsLoading)
                        }
                        Label(model.phase.title, systemImage: model.phase == .connected ? "checkmark.circle.fill" : "circle.dotted")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(model.phase == .connected ? Color.green : Color.secondary)
                        Button {
                            addRequest = AddTorrentRequest()
                        } label: {
                            Label("Add Torrent", systemImage: "plus")
                        }
                        .keyboardShortcut("n", modifiers: .command)
                        .help("Add a magnet link, URL, or torrent file")

                        Button {
                            showInspector.toggle()
                        } label: {
                            Label("Inspector", systemImage: "sidebar.trailing")
                        }
                        .keyboardShortcut("i", modifiers: [.command, .option])
                        .disabled(selectedTorrent == nil || isExplore)
                    }
                }
                .inspector(isPresented: inspectorPresented) {
                    if let selectedTorrent {
                        InspectorView(torrent: selectedTorrent)
                            .inspectorColumnWidth(min: 300, ideal: 360, max: 480)
                    }
                }
        }
        .navigationSplitViewStyle(.balanced)
        .frame(minWidth: 860, minHeight: 540)
        .sheet(item: $addRequest, onDismiss: {
            if !queuedAddRequests.isEmpty {
                addRequest = queuedAddRequests.removeFirst()
            }
        }) { request in
            AddTorrentView(request: request)
                .environmentObject(model)
        }
        .confirmationDialog(
            "Delete Torrent?",
            isPresented: deletionPresented,
            titleVisibility: .visible,
            presenting: torrentPendingDeletion
        ) { torrent in
            Button("Delete Torrent Only", role: .destructive) {
                Task { await model.delete(torrent, deleteFiles: false) }
                torrentPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                torrentPendingDeletion = nil
            }
        } message: { torrent in
            Text("“\(torrent.name)” will be removed from FreeHarbor. Its downloaded files will be kept.")
        }
        .confirmationDialog(
            "Delete Torrent and Files?",
            isPresented: fileDeletionPresented,
            titleVisibility: .visible,
            presenting: torrentPendingFileDeletion
        ) { torrent in
            Button("Delete Torrent and Files", role: .destructive) {
                Task { await model.delete(torrent, deleteFiles: true) }
                torrentPendingFileDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                torrentPendingFileDeletion = nil
            }
        } message: { torrent in
            Text("“\(torrent.name)” and all of its downloaded content will be permanently deleted. This cannot be undone.")
        }
        .onChange(of: sidebarSelection) { _, _ in
            selectedHash = nil
        }
        .onAppear {
            if let openEvent {
                handleExternalURLs(openEvent.urls)
                self.openEvent = nil
            }
        }
        .onChange(of: openEvent) { _, event in
            guard let event else {
                return
            }
            handleExternalURLs(event.urls)
            openEvent = nil
        }
        .onChange(of: model.torrents.map(\.id)) { _, hashes in
            if let selectedHash, !hashes.contains(selectedHash) {
                self.selectedHash = nil
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        if isExplore {
            ExploreView(onSelectTorrent: { hash in
                sidebarSelection = .status(.all)
                selectedHash = hash
                showInspector = true
            })
        }
        else {
            VStack(spacing: 0) {
                if let lastError = model.lastError {
                    errorBanner(lastError)
                }
                Divider()
                if filteredTorrents.isEmpty {
                    ContentUnavailableView {
                        Label(emptyTitle, systemImage: "arrow.down.circle")
                    } description: {
                        Text(emptyDescription)
                    } actions: {
                        Button("Add Torrent") { addRequest = AddTorrentRequest() }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                else {
                    List(filteredTorrents, selection: $selectedHash) { torrent in
                        TorrentRowView(
                            torrent: torrent,
                            onDelete: { torrentPendingDeletion = torrent },
                            onDeleteFiles: { torrentPendingFileDeletion = torrent }
                        )
                        .tag(torrent.hash)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 4, leading: 18, bottom: 4, trailing: 18))
                    }
                    .listStyle(.plain)
                }
                Divider()
                statusBar
            }
            .overlay {
                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                        .padding(10)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        }
    }

    private var statusBar: some View {
        HStack(spacing: 18) {
            Label(Format.speed(model.serverState.downloadSpeed), systemImage: "arrow.down")
                .foregroundStyle(Color.accentColor)
            Label(Format.speed(model.serverState.uploadSpeed), systemImage: "arrow.up")
                .foregroundStyle(.secondary)
            Label("\(model.serverState.dhtNodes) DHT", systemImage: "point.3.connected.trianglepath.dotted")
                .foregroundStyle(.secondary)
            Spacer()
            Label(model.serverState.connectionStatus.capitalized, systemImage: connectionIcon)
                .foregroundStyle(.secondary)
            Text(model.activeServer)
                .foregroundStyle(.tertiary)
        }
        .font(.caption.monospacedDigit())
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(.bar)
    }

    private var connectionIcon: String {
        switch model.serverState.connectionStatus {
        case "connected": "network"
        case "firewalled": "network.slash"
        default: "bolt.horizontal.circle"
        }
    }

    private var filteredTorrents: [Torrent] {
        switch sidebarSelection {
        case .status(let filter):
            model.torrents.filter(filter.matches)
        case .category(let category):
            model.torrents.filter { $0.category == category }
        case .tag(let tag):
            model.torrents.filter { $0.tags.contains(tag) }
        default:
            model.torrents
        }
    }

    private var selectedTorrent: Torrent? {
        model.torrents.first { $0.hash == selectedHash }
    }

    private var isExplore: Bool {
        sidebarSelection == .explore
    }

    private var contentTitle: String {
        switch sidebarSelection {
        case .explore: "Explore"
        case .status(let filter): filter.title
        case .category(let category): category
        case .tag(let tag): "#\(tag)"
        case nil: "Transfers"
        }
    }

    private var emptyTitle: String {
        model.torrents.isEmpty ? "No transfers" : "No matching transfers"
    }

    private var emptyDescription: String {
        model.torrents.isEmpty
            ? "Add a magnet link or drag a .torrent file here to begin."
            : "Choose another filter or add a new torrent."
    }

    private var inspectorPresented: Binding<Bool> {
        Binding(
            get: { showInspector && selectedTorrent != nil && !isExplore },
            set: { showInspector = $0 }
        )
    }

    private var deletionPresented: Binding<Bool> {
        Binding(
            get: { torrentPendingDeletion != nil },
            set: { if !$0 { torrentPendingDeletion = nil } }
        )
    }

    private var fileDeletionPresented: Binding<Bool> {
        Binding(
            get: { torrentPendingFileDeletion != nil },
            set: { if !$0 { torrentPendingFileDeletion = nil } }
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(message)
                .lineLimit(2)
            Spacer()
            if model.pollingCanRetry {
                Button("Retry") {
                    Task { await model.start() }
                }
            }
        }
        .font(.callout)
        .foregroundStyle(Color(nsColor: .systemOrange))
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(nsColor: .systemOrange).opacity(0.08))
    }

    private func presentAddRequest(_ request: AddTorrentRequest) {
        guard addRequest != request, !queuedAddRequests.contains(request) else {
            return
        }
        if addRequest == nil {
            addRequest = request
        }
        else {
            queuedAddRequests.append(request)
        }
    }

    private func handleExternalURLs(_ urls: [URL]) {
        let files = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "torrent" }
        if !files.isEmpty {
            selectedHash = nil
            sidebarSelection = .status(.all)
            presentAddRequest(AddTorrentRequest(fileURLs: files))
            return
        }
        let links = urls.filter { $0.scheme?.lowercased() == "magnet" }.map(\.absoluteString)
        if !links.isEmpty {
            selectedHash = nil
            sidebarSelection = .status(.all)
            presentAddRequest(AddTorrentRequest(linkText: links.joined(separator: "\n")))
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        guard !fileProviders.isEmpty else {
            return false
        }
        Task {
            var files: [URL] = []
            for provider in fileProviders {
                if let url = await droppedFileURL(from: provider), url.pathExtension.lowercased() == "torrent" {
                    files.append(url)
                }
            }
            guard !files.isEmpty else {
                return
            }
            sidebarSelection = .status(.all)
            presentAddRequest(AddTorrentRequest(fileURLs: files))
        }
        return true
    }

    private func droppedFileURL(from provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let url = item as? URL {
                    continuation.resume(returning: url)
                }
                else if let data = item as? Data {
                    continuation.resume(returning: URL(dataRepresentation: data, relativeTo: nil))
                }
                else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}

private extension AppState {
    var pollingCanRetry: Bool {
        if case .failed = phase {
            return true
        }
        return false
    }
}
