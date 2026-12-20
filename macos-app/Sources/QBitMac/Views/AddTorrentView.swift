import AppKit
import QBitMacCore
import SwiftUI
import UniformTypeIdentifiers

struct AddTorrentRequest: Identifiable, Equatable {
    let id = UUID()
    var linkText = ""
    var fileURLs: [URL] = []

    static func == (left: Self, right: Self) -> Bool {
        left.linkText == right.linkText && left.fileURLs == right.fileURLs
    }
}

struct AddTorrentView: View {
    enum SourceMode: String, CaseIterable {
        case links = "Magnet / URL"
        case files = "Torrent Files"
    }

    let request: AddTorrentRequest
    @EnvironmentObject private var model: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var sourceMode = SourceMode.links
    @State private var linkText = ""
    @State private var fileURLs: [URL] = []
    @State private var savePath = ""
    @State private var category = ""
    @State private var tags = ""
    @State private var startImmediately = true
    @State private var isAdding = false
    @State private var errorMessage: String?

    init(request: AddTorrentRequest) {
        self.request = request
        _linkText = State(initialValue: request.linkText)
        _fileURLs = State(initialValue: request.fileURLs)
        _sourceMode = State(initialValue: request.fileURLs.isEmpty ? .links : .files)
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Picker("Source", selection: $sourceMode) {
                    ForEach(SourceMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if sourceMode == .links {
                    Section("Magnet links or torrent URLs") {
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: $linkText)
                                .font(.body.monospaced())
                                .frame(minHeight: 100)
                            if linkText.isEmpty {
                                Text("magnet:?xt=urn:btih:…")
                                    .foregroundStyle(.tertiary)
                                    .padding(.leading, 5)
                                    .padding(.top, 8)
                                    .allowsHitTesting(false)
                            }
                        }
                        Text("Separate multiple links with a new line.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                else {
                    Section("Torrent files") {
                        if fileURLs.isEmpty {
                            Text("No files selected")
                                .foregroundStyle(.secondary)
                        }
                        else {
                            ForEach(fileURLs, id: \.self) { url in
                                Label(url.lastPathComponent, systemImage: "doc")
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        Button("Choose Files…", action: chooseFiles)
                    }
                }

                Section("Options") {
                    LabeledContent("Save path") {
                        HStack {
                            TextField(model.preferences?.savePath ?? "~/Downloads", text: $savePath)
                            Button("Choose…", action: chooseSavePath)
                        }
                    }
                    TextField("Category (optional)", text: $category)
                    TextField("Tags, separated by commas", text: $tags)
                    Toggle("Start immediately", isOn: $startImmediately)
                }

                if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color(nsColor: .systemRed))
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add Torrent") { addTorrents() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isAdding || !hasSource)
            }
            .padding()
            .overlay(alignment: .leading) {
                if isAdding {
                    ProgressView()
                        .controlSize(.small)
                        .padding(.leading)
                }
            }
        }
        .frame(width: 580, height: 560)
    }

    private var hasSource: Bool {
        switch sourceMode {
        case .links:
            !linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .files:
            !fileURLs.isEmpty
        }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.title = "Choose Torrent Files"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [UTType(filenameExtension: "torrent")].compactMap { $0 }
        guard panel.runModal() == .OK else {
            return
        }
        fileURLs.append(contentsOf: panel.urls.filter { !fileURLs.contains($0) })
    }

    private func chooseSavePath() {
        let panel = NSOpenPanel()
        panel.title = "Choose Download Location"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        savePath = url.path
    }

    private func addTorrents() {
        guard !isAdding else {
            return
        }
        isAdding = true
        errorMessage = nil
        let path = savePath.trimmingCharacters(in: .whitespacesAndNewlines)
        let categoryName = category.trimmingCharacters(in: .whitespacesAndNewlines)
        let tagList = tags.split(separator: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty }

        Task {
            do {
                switch sourceMode {
                case .links:
                    try await model.addTorrent(
                        url: linkText.trimmingCharacters(in: .whitespacesAndNewlines),
                        savePath: path.isEmpty ? nil : path,
                        category: categoryName.isEmpty ? nil : categoryName,
                        tags: tagList,
                        stopped: !startImmediately
                    )
                case .files:
                    for fileURL in fileURLs {
                        try await model.addTorrent(
                            fileURL: fileURL,
                            savePath: path.isEmpty ? nil : path,
                            category: categoryName.isEmpty ? nil : categoryName,
                            tags: tagList,
                            stopped: !startImmediately
                        )
                    }
                }
                isAdding = false
                dismiss()
            }
            catch {
                isAdding = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
