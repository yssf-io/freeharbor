import QBitAPI
import QBitMacCore
import SwiftUI

struct TorrentRowView: View {
    let torrent: Torrent
    let onDelete: () -> Void
    let onDeleteFiles: () -> Void
    @EnvironmentObject private var model: AppState
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: leadingIconName)
                    .foregroundStyle(leadingIconColor)
                Text(torrent.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 12)
                Text(Format.state(torrent.state))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button {
                        Task { await model.setStopped(!torrent.isStopped, torrent: torrent) }
                    } label: {
                        Image(systemName: torrent.isStopped ? "play.fill" : "pause.fill")
                    }
                    .help(torrent.isStopped ? "Resume" : "Pause")
                    Button {
                        Reveal.inFinder(torrent)
                    } label: {
                        Image(systemName: "folder")
                    }
                    .help("Reveal in Finder")
                }
                .buttonStyle(.borderless)
                .opacity(isHovering ? 1 : 0)
            }

            TransferProgressBar(value: torrent.progress, isComplete: torrent.progress >= 1)

            HStack(spacing: 14) {
                Label(sizeDescription, systemImage: "internaldrive")
                Label(Format.speed(torrent.downloadSpeed), systemImage: "arrow.down")
                Label(Format.speed(torrent.uploadSpeed), systemImage: "arrow.up")
                Label(Format.eta(torrent.eta), systemImage: "clock")
                Label("\(torrent.seeds) seeds · \(torrent.leechers) peers", systemImage: "person.2")
                Spacer()
                Text("\(Int(torrent.progress * 100))% · Ratio \(String(format: "%.2f", torrent.ratio))")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(torrent.isStopped ? "Resume" : "Pause") {
                Task { await model.setStopped(!torrent.isStopped, torrent: torrent) }
            }
            Button("Reveal in Finder") { Reveal.inFinder(torrent) }
            Button("Copy Magnet Link") { TorrentActions.copyMagnetLink(torrent) }
            Button("Force Recheck") {
                Task { await model.forceRecheck(torrent) }
            }
            Divider()
            Button("Delete…", role: .destructive, action: onDelete)
            Button("Delete with Files…", role: .destructive, action: onDeleteFiles)
        }
    }

    private var sizeDescription: String {
        if torrent.progress >= 1 {
            return Format.bytes(torrent.size)
        }
        return "\(Format.bytes(torrent.completed)) / \(Format.bytes(torrent.size))"
    }

    private var leadingIconName: String {
        if ["error", "missingFiles"].contains(torrent.state) {
            return "exclamationmark.triangle"
        }
        if ["uploading", "forcedUP", "queuedUP", "stalledUP"].contains(torrent.state) {
            return "arrow.up.circle"
        }
        if ["stoppedUP", "pausedUP"].contains(torrent.state) {
            return "checkmark.circle"
        }
        if ["stoppedDL", "pausedDL"].contains(torrent.state) {
            return "pause.circle"
        }
        if ["checkingDL", "checkingUP", "checkingResumeData"].contains(torrent.state) {
            return "arrow.triangle.2.circlepath"
        }
        return torrent.progress >= 1 ? "checkmark.circle" : "arrow.down.circle"
    }

    private var leadingIconColor: Color {
        if ["error", "missingFiles"].contains(torrent.state) {
            return Color(nsColor: .systemRed)
        }
        if ["uploading", "forcedUP", "queuedUP", "stalledUP"].contains(torrent.state) {
            return Color(nsColor: .systemGreen)
        }
        if torrent.isStopped || torrent.progress >= 1 {
            return Color(nsColor: .secondaryLabelColor)
        }
        return .accentColor
    }
}

private struct TransferProgressBar: View {
    let value: Double
    let isComplete: Bool

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(nsColor: .separatorColor).opacity(0.35))
                Capsule()
                    .fill(isComplete ? Color(nsColor: .systemGreen).opacity(0.65) : Color.accentColor.opacity(0.65))
                    .frame(width: geometry.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 4)
        .accessibilityLabel("Download progress")
        .accessibilityValue("\(Int(min(1, max(0, value)) * 100)) percent")
    }
}
