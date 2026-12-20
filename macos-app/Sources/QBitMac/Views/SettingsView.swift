import AppKit
import QBitAPI
import QBitMacCore
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppState
    @State private var draft = SettingsDraft()
    @State private var catalogURL = ""
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                generalSettings
                    .tabItem { Label("General", systemImage: "gear") }
                speedSettings
                    .tabItem { Label("Speed", systemImage: "speedometer") }
                seedingSettings
                    .tabItem { Label("Seeding", systemImage: "arrow.triangle.2.circlepath") }
                exploreSettings
                    .tabItem { Label("Explore", systemImage: "safari") }
            }
            .padding(.bottom, 8)

            Divider()
            HStack(spacing: 8) {
                if isSaving {
                    ProgressView()
                        .controlSize(.small)
                }
                if let statusMessage {
                    Text(statusMessage)
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(Color(nsColor: .systemRed))
                        .lineLimit(2)
                }
                Spacer()
                Button("Save Changes", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSaving || model.preferences == nil)
            }
            .padding()
        }
        .frame(width: 570, height: 410)
        .task {
            if model.preferences == nil {
                do {
                    try await model.refreshPreferences()
                }
                catch {
                    errorMessage = error.localizedDescription
                }
            }
            syncDraft()
            catalogURL = model.catalogRemoteURLString
        }
        .onChange(of: model.preferences) { _, _ in
            syncDraft()
        }
        .onChange(of: model.catalogRemoteURLString) { _, value in
            catalogURL = value
        }
    }

    private var generalSettings: some View {
        Form {
            Section("Downloads") {
                LabeledContent("Default save path") {
                    HStack {
                        TextField("Download location", text: $draft.savePath)
                        Button("Choose…", action: chooseSavePath)
                    }
                }
            }
            Section("Connection") {
                LabeledContent("Listening port") {
                    TextField("Port", value: $draft.listenPort, format: .number)
                        .frame(width: 100)
                        .multilineTextAlignment(.trailing)
                }
                Text("Use a port between 1 and 65535. Your router or firewall must allow incoming connections for the best peer connectivity.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var speedSettings: some View {
        Form {
            Section("Global Transfer Limits") {
                LabeledContent("Download limit") {
                    HStack {
                        TextField("Download", value: $draft.downloadLimit, format: .number)
                            .frame(width: 100)
                            .multilineTextAlignment(.trailing)
                        Text("KiB/s")
                    }
                }
                LabeledContent("Upload limit") {
                    HStack {
                        TextField("Upload", value: $draft.uploadLimit, format: .number)
                            .frame(width: 100)
                            .multilineTextAlignment(.trailing)
                        Text("KiB/s")
                    }
                }
                Text("Set either limit to 0 for unlimited bandwidth.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var seedingSettings: some View {
        Form {
            Section("Share Ratio") {
                Toggle("Stop or pause at a share ratio", isOn: $draft.maximumRatioEnabled)
                LabeledContent("Maximum ratio") {
                    TextField("Ratio", value: $draft.maximumRatio, format: .number)
                        .frame(width: 100)
                        .multilineTextAlignment(.trailing)
                        .disabled(!draft.maximumRatioEnabled)
                }
            }
            Section("Seeding Time") {
                Toggle("Limit seeding time", isOn: $draft.maximumSeedingTimeEnabled)
                LabeledContent("Maximum time") {
                    HStack {
                        TextField("Minutes", value: $draft.maximumSeedingTime, format: .number)
                            .frame(width: 100)
                            .multilineTextAlignment(.trailing)
                            .disabled(!draft.maximumSeedingTimeEnabled)
                        Text("minutes")
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var exploreSettings: some View {
        Form {
            Section("Remote Catalog") {
                TextField("Catalog JSON URL", text: $catalogURL)
                Text("Use an HTTP or HTTPS URL returning a versioned catalog.json document. If it cannot be reached, Explore uses the bundled legal-torrent catalog.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Use Default URL") {
                    catalogURL = CatalogService.defaultRemoteURL.absoluteString
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func chooseSavePath() {
        let panel = NSOpenPanel()
        panel.title = "Choose Default Download Location"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else {
            return
        }
        draft.savePath = url.path
        statusMessage = nil
    }

    private func syncDraft() {
        guard let preferences = model.preferences else {
            return
        }
        draft = SettingsDraft(preferences: preferences)
    }

    private func save() {
        do {
            let update = try draft.validated()
            let newCatalogURL = catalogURL.trimmingCharacters(in: .whitespacesAndNewlines)
            isSaving = true
            statusMessage = nil
            errorMessage = nil
            Task {
                do {
                    if newCatalogURL != model.catalogRemoteURLString {
                        try await model.updateCatalogRemoteURL(newCatalogURL)
                    }
                    try await model.updatePreferences(update)
                    isSaving = false
                    statusMessage = "Saved"
                }
                catch {
                    isSaving = false
                    errorMessage = error.localizedDescription
                }
            }
        }
        catch {
            errorMessage = error.localizedDescription
            statusMessage = nil
        }
    }
}

private struct SettingsDraft {
    var savePath = ""
    var downloadLimit = 0
    var uploadLimit = 0
    var listenPort = 6881
    var maximumRatio = 1.0
    var maximumRatioEnabled = false
    var maximumSeedingTime = 60
    var maximumSeedingTimeEnabled = false

    init() {}

    init(preferences: Preferences) {
        savePath = preferences.savePath
        downloadLimit = Int(clamping: preferences.downloadLimit)
        uploadLimit = Int(clamping: preferences.uploadLimit)
        listenPort = preferences.listenPort
        maximumRatio = preferences.maximumRatio >= 0 ? preferences.maximumRatio : 1
        maximumRatioEnabled = preferences.maximumRatioEnabled
        maximumSeedingTime = preferences.maximumSeedingTime >= 0 ? preferences.maximumSeedingTime : 60
        maximumSeedingTimeEnabled = preferences.maximumSeedingTimeEnabled
    }

    func validated() throws -> PreferenceUpdate {
        guard !savePath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw SettingsValidationError.emptySavePath
        }
        guard (1...65_535).contains(listenPort) else {
            throw SettingsValidationError.invalidPort
        }
        guard downloadLimit >= 0, uploadLimit >= 0 else {
            throw SettingsValidationError.negativeSpeedLimit
        }
        guard maximumRatio >= 0, maximumSeedingTime >= 0 else {
            throw SettingsValidationError.negativeSeedingLimit
        }
        return PreferenceUpdate(
            savePath: savePath.trimmingCharacters(in: .whitespacesAndNewlines),
            downloadLimit: Int64(downloadLimit),
            uploadLimit: Int64(uploadLimit),
            listenPort: listenPort,
            maximumRatio: maximumRatio,
            maximumRatioEnabled: maximumRatioEnabled,
            maximumSeedingTime: maximumSeedingTime,
            maximumSeedingTimeEnabled: maximumSeedingTimeEnabled
        )
    }
}

private enum SettingsValidationError: Error, LocalizedError {
    case emptySavePath
    case invalidPort
    case negativeSpeedLimit
    case negativeSeedingLimit

    var errorDescription: String? {
        switch self {
        case .emptySavePath: "Choose a default save path."
        case .invalidPort: "The listening port must be between 1 and 65535."
        case .negativeSpeedLimit: "Speed limits must be 0 or greater."
        case .negativeSeedingLimit: "Seeding limits must be 0 or greater."
        }
    }
}
