import QBitMacCore
import SwiftUI

struct ExploreView: View {
    let onSelectTorrent: (String) -> Void
    @EnvironmentObject private var model: AppState
    @State private var searchText = ""
    @State private var selectedCategory = "All"
    @State private var needsSeedsOnly = false
    @State private var addingIDs: Set<String> = []
    @State private var actionError: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Verified legal torrents")
                            .font(.title2.weight(.semibold))
                        Text("Download open culture and research. Seed it forward.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if model.catalogIsLoading {
                        ProgressView()
                            .controlSize(.small)
                    }
                }

                HStack(spacing: 12) {
                    Label("Search catalog", systemImage: "magnifyingglass")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                    TextField("Title, description, or tag", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 360)
                    Picker("Category", selection: $selectedCategory) {
                        ForEach(categories, id: \.self) { category in
                            Text(category).tag(category)
                        }
                    }
                    .frame(width: 150)
                    Button {
                        needsSeedsOnly.toggle()
                    } label: {
                        Label("Needs seeds", systemImage: "leaf.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(needsSeedsOnly ? Color(nsColor: .systemOrange) : .secondary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(
                                needsSeedsOnly ? Color(nsColor: .systemOrange).opacity(0.16) : Color(nsColor: .quaternaryLabelColor),
                                in: Capsule()
                            )
                            .overlay {
                                Capsule()
                                    .stroke(needsSeedsOnly ? Color(nsColor: .systemOrange).opacity(0.45) : .clear)
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(needsSeedsOnly ? .isSelected : [])
                }

                if let actionError {
                    Label(actionError, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(Color(nsColor: .systemRed))
                }
            }
            .padding(20)

            Divider()

            if model.catalogEntries.isEmpty && model.catalogIsLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading the catalog…")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            else if filteredEntries.isEmpty {
                ContentUnavailableView(
                    "No matching entries",
                    systemImage: "magnifyingglass",
                    description: Text("Try another search or category.")
                )
            }
            else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 285), spacing: 16)], spacing: 16) {
                        ForEach(filteredEntries) { entry in
                            CatalogCard(
                                entry: entry,
                                isAdding: addingIDs.contains(entry.id),
                                isAdded: model.isCatalogEntryPresent(entry),
                                canSelect: model.torrentHash(for: entry) != nil,
                                action: { add(entry) },
                                onSelect: {
                                    if let hash = model.torrentHash(for: entry) {
                                        onSelectTorrent(hash)
                                    }
                                }
                            )
                        }
                    }
                    .padding(20)
                }
            }

            Divider()
            HStack(spacing: 8) {
                Text(model.catalogSource == .remote ? "Remote catalog" : "Catalog")
                Text("· \(filteredEntries.count == model.catalogEntries.count ? "\(model.catalogEntries.count)" : "\(filteredEntries.count) of \(model.catalogEntries.count)") entries")
                if let notice = model.catalogNotice {
                    Text("· \(notice)")
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(.bar)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .task {
            if model.catalogEntries.isEmpty {
                await model.loadCatalog()
            }
        }
        .onChange(of: model.catalogEntries) { _, entries in
            let availableCategories = Set(entries.map(\.category))
            if selectedCategory != "All", !availableCategories.contains(selectedCategory) {
                selectedCategory = "All"
            }
        }
    }

    private var categories: [String] {
        ["All"] + Set(model.catalogEntries.map(\.category)).sorted()
    }

    private var filteredEntries: [CatalogEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.catalogEntries.filter { entry in
            if selectedCategory != "All", entry.category != selectedCategory {
                return false
            }
            if needsSeedsOnly && !entry.needsSeeds {
                return false
            }
            guard !query.isEmpty else {
                return true
            }
            let searchable = ([entry.title, entry.description, entry.category] + entry.tags)
                .joined(separator: " ")
                .lowercased()
            return searchable.contains(query)
        }
    }

    private func add(_ entry: CatalogEntry) {
        guard !addingIDs.contains(entry.id) else {
            return
        }
        addingIDs.insert(entry.id)
        actionError = nil
        Task {
            defer { addingIDs.remove(entry.id) }
            do {
                try await model.downloadCatalogEntry(entry)
            }
            catch {
                actionError = error.localizedDescription
            }
        }
    }
}

private struct CatalogCard: View {
    let entry: CatalogEntry
    let isAdding: Bool
    let isAdded: Bool
    let canSelect: Bool
    let action: () -> Void
    let onSelect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 8) {
                Text(entry.category.uppercased())
                    .font(.caption2.weight(.semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                if entry.needsSeeds {
                    Label("Needs seeds", systemImage: "leaf.fill")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(Color(nsColor: .systemOrange))
                }
            }

            Text(entry.title)
                .font(.headline)
                .lineLimit(2)
                .frame(minHeight: 38, alignment: .topLeading)

            Text(entry.description)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)

            Spacer(minLength: 2)

            VStack(alignment: .leading, spacing: 4) {
                Label(Format.bytes(entry.sizeBytes), systemImage: "internaldrive")
                Label(entry.license, systemImage: "doc.plaintext")
                    .lineLimit(1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            Divider()

            HStack {
                if let sourceURL = entry.sourceURL {
                    Link(destination: sourceURL) {
                        Label("Source", systemImage: "arrow.up.right.square")
                            .font(.caption)
                    }
                }
                Spacer()
                Button(action: isAdded ? onSelect : action) {
                    if isAdding {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 72)
                    }
                    else {
                        Label(
                            isAdded ? "Added" : (entry.needsSeeds ? "Seed" : "Download"),
                            systemImage: isAdded ? "checkmark" : "arrow.down.circle"
                        )
                        .frame(minWidth: 72)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(isAdded ? Color(nsColor: .systemGreen) : .accentColor)
                .disabled(isAdding || (isAdded && !canSelect))
                .help(isAdded ? "Show in All Transfers" : "Add to qBittorrent")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 255, alignment: .topLeading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(.quaternary, lineWidth: 1)
        }
    }
}
