import QBitAPI
import QBitMacCore
import SwiftUI

struct TorrentRowView: View {
    let torrent: Torrent
    let onDelete: () -> Void
    @EnvironmentObject private var model: AppState
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: torrent.isStopped ? "pause.circle" : "arrow.down.circle")
                    .foregroundStyle(torrent.isStopped ? .secondary : Color.accentColor)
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
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                    }
                    .help("Delete")
                }
                .buttonStyle(.borderless)
                .opacity(isHovering ? 1 : 0)
            }

            ProgressView(value: min(1, max(0, torrent.progress)))
                .progressViewStyle(.linear)
                .tint(torrent.progress >= 1 ? .green : .accentColor)

            HStack(spacing: 16) {
                Label("\(Int(torrent.progress * 100))%", systemImage: "chart.bar.fill")
                Label(Format.speed(torrent.downloadSpeed), systemImage: "arrow.down")
                Label(Format.speed(torrent.uploadSpeed), systemImage: "arrow.up")
                Label(Format.eta(torrent.eta), systemImage: "clock")
                Label("\(torrent.peerCount)", systemImage: "person.2")
                Spacer()
                Text(String(format: "Ratio %.2f", torrent.ratio))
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
            Divider()
            Button("Delete…", role: .destructive, action: onDelete)
        }
    }
}
