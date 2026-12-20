import QBitAPI
import QBitMacCore
import SwiftUI

struct InspectorView: View {
    enum Tab: String, CaseIterable {
        case overview = "Overview"
        case files = "Files"
        case trackers = "Trackers"
        case peers = "Peers"
    }

    let torrent: Torrent
    @EnvironmentObject private var model: AppState
    @State private var selectedTab = Tab.overview
    @State private var files: [TorrentFile] = []
    @State private var trackers: [TorrentTracker] = []
    @State private var peers: [TorrentPeer] = []
    @State private var detailError: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(torrent.name)
                    .font(.headline)
                    .lineLimit(2)
                    .textSelection(.enabled)
                Picker("Inspector", selection: $selectedTab) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding()
            Divider()

            Group {
                switch selectedTab {
                case .overview:
                    OverviewInspectorView(torrent: torrent, samples: model.speedHistory(for: torrent.hash))
                case .files:
                    FilesInspectorView(files: files, onPriority: setFilePriority)
                case .trackers:
                    TrackersInspectorView(trackers: trackers)
                case .peers:
                    PeersInspectorView(peers: peers)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let detailError {
                Divider()
                Label(detailError, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Color(nsColor: .systemOrange))
                    .lineLimit(2)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor))
        .task(id: torrent.hash) {
            await loadDetails()
        }
    }

    private func loadDetails() async {
        files = []
        trackers = []
        peers = []
        detailError = nil

        do {
            files = try await model.torrentFiles(hash: torrent.hash)
        }
        catch {
            detailError = error.localizedDescription
        }
        do {
            trackers = try await model.torrentTrackers(hash: torrent.hash)
        }
        catch {
            detailError = error.localizedDescription
        }

        while !Task.isCancelled {
            do {
                let snapshot = try await model.torrentPeers(hash: torrent.hash)
                peers = snapshot.peers.values.sorted { $0.address < $1.address }
            }
            catch is CancellationError {
                break
            }
            catch {
                detailError = error.localizedDescription
                break
            }
            do {
                try await Task.sleep(for: .seconds(2))
            }
            catch {
                break
            }
        }
    }

    private func setFilePriority(fileIDs: [Int], priority: TorrentFilePriority) {
        Task {
            do {
                try await model.setFilePriority(hash: torrent.hash, fileIDs: fileIDs, priority: priority)
                files = try await model.torrentFiles(hash: torrent.hash)
                detailError = nil
            }
            catch {
                detailError = error.localizedDescription
            }
        }
    }
}

struct InspectorEmptyView: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.callout.weight(.medium))
            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
