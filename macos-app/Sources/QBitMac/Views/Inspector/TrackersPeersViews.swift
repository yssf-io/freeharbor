import QBitAPI
import SwiftUI

struct TrackersInspectorView: View {
    let trackers: [TorrentTracker]

    var body: some View {
        if trackers.isEmpty {
            InspectorEmptyView(
                title: "No trackers",
                systemImage: "antenna.radiowaves.left.and.right.slash",
                description: "This torrent does not advertise any trackers. DHT and peer exchange may still be active."
            )
        }
        else {
            List(trackers) { tracker in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Circle()
                            .fill(tracker.status == 2 ? Color.green : Color.secondary)
                            .frame(width: 7, height: 7)
                        Text(tracker.statusTitle)
                            .font(.caption.weight(.medium))
                        Spacer()
                        if tracker.tier >= 0 {
                            Text("Tier \(tracker.tier)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text(tracker.url)
                        .font(.caption.monospaced())
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    HStack(spacing: 12) {
                        Text("\(max(0, tracker.seedCount)) seeds")
                        Text("\(max(0, tracker.leecherCount)) leechers")
                        Text("\(max(0, tracker.peerCount)) peers")
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    if !tracker.message.isEmpty {
                        Text(tracker.message)
                            .font(.caption2)
                            .foregroundStyle(Color(nsColor: .systemOrange))
                    }
                }
                .padding(.vertical, 6)
            }
            .listStyle(.plain)
        }
    }
}

struct PeersInspectorView: View {
    let peers: [TorrentPeer]

    var body: some View {
        if peers.isEmpty {
            InspectorEmptyView(
                title: "No connected peers",
                systemImage: "person.2.slash",
                description: "Connected peers and their live transfer rates will appear here."
            )
        }
        else {
            List(peers) { peer in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(peer.address)
                            .font(.callout.monospaced().weight(.medium))
                        if peer.port > 0 {
                            Text(":\(peer.port)")
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(peer.progress >= 1 ? "Seed" : "Peer")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(peer.progress >= 1 ? Color(nsColor: .systemGreen) : .secondary)
                        Text("\(Int(peer.progress * 100))%")
                            .font(.caption.monospacedDigit())
                    }
                    Text(peer.client)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    HStack(spacing: 12) {
                        Label(Format.speed(peer.downloadSpeed), systemImage: "arrow.down")
                        Label(Format.speed(peer.uploadSpeed), systemImage: "arrow.up")
                        Spacer()
                        if !peer.country.isEmpty {
                            Text(peer.country)
                        }
                        else if !peer.connection.isEmpty {
                            Text(peer.connection)
                        }
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    ProgressView(value: min(1, max(0, peer.progress)))
                        .controlSize(.small)
                }
                .padding(.vertical, 6)
            }
            .listStyle(.plain)
        }
    }
}
