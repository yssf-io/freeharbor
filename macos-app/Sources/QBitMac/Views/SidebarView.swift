import QBitAPI
import QBitMacCore
import SwiftUI

enum TorrentFilter: String, CaseIterable, Identifiable {
    case all, downloading, seeding, completed, paused

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All Transfers"
        case .downloading: "Downloading"
        case .seeding: "Seeding"
        case .completed: "Completed"
        case .paused: "Paused"
        }
    }

    var icon: String {
        switch self {
        case .all: "tray.full"
        case .downloading: "arrow.down.circle"
        case .seeding: "arrow.up.circle"
        case .completed: "checkmark.circle"
        case .paused: "pause.circle"
        }
    }

    func matches(_ torrent: Torrent) -> Bool {
        switch self {
        case .all:
            true
        case .downloading:
            ["downloading", "stalledDL", "metaDL", "forcedDL", "queuedDL", "checkingDL"].contains(torrent.state)
        case .seeding:
            ["uploading", "stalledUP", "forcedUP", "queuedUP"].contains(torrent.state)
        case .completed:
            torrent.progress >= 1
        case .paused:
            torrent.isStopped
        }
    }
}

enum SidebarItem: Hashable {
    case explore
    case status(TorrentFilter)
    case category(String)
    case tag(String)
}

struct SidebarView: View {
    @EnvironmentObject private var model: AppState
    @Binding var selection: SidebarItem?

    var body: some View {
        List(selection: $selection) {
            Section("Library") {
                Label("Explore", systemImage: "safari")
                    .tag(SidebarItem.explore)
            }

            Section("Transfers") {
                ForEach(TorrentFilter.allCases) { filter in
                    Label(filter.title, systemImage: filter.icon)
                        .badge(model.torrents.filter(filter.matches).count)
                        .tag(SidebarItem.status(filter))
                }
            }

            if !model.categories.isEmpty {
                Section("Categories") {
                    ForEach(model.categories.map(\.name).sorted(), id: \.self) { category in
                        Label(category, systemImage: "folder")
                            .badge(model.torrents.filter { $0.category == category }.count)
                            .tag(SidebarItem.category(category))
                    }
                }
            }

            if !model.tags.isEmpty {
                Section("Tags") {
                    ForEach(Array(model.tags).sorted(), id: \.self) { tag in
                        Label(tag, systemImage: "tag")
                            .badge(model.torrents.filter { $0.tags.contains(tag) }.count)
                            .tag(SidebarItem.tag(tag))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
    }
}
