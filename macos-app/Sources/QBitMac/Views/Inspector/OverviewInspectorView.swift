import AppKit
import Charts
import QBitAPI
import QBitMacCore
import SwiftUI

struct OverviewInspectorView: View {
    let torrent: Torrent
    let samples: [SpeedSample]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Live Speed")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Label("Download", systemImage: "circle.fill")
                            .foregroundStyle(Color.accentColor)
                        Label("Upload", systemImage: "circle.fill")
                            .foregroundStyle(.orange)
                    }
                    .font(.caption)

                    Chart {
                        RuleMark(y: .value("Zero", 0))
                            .foregroundStyle(.quaternary)
                        ForEach(samples) { sample in
                            LineMark(
                                x: .value("Time", sample.date),
                                y: .value("Bytes/s", sample.downloadSpeed),
                                series: .value("Direction", "Download")
                            )
                            .foregroundStyle(Color.accentColor)
                            .interpolationMethod(.catmullRom)
                            LineMark(
                                x: .value("Time", sample.date),
                                y: .value("Bytes/s", sample.uploadSpeed),
                                series: .value("Direction", "Upload")
                            )
                            .foregroundStyle(.orange)
                            .interpolationMethod(.catmullRom)
                        }
                    }
                    .chartLegend(.hidden)
                    .chartYAxis {
                        AxisMarks(position: .leading) { value in
                            let speed = value.as(Int64.self) ?? value.as(Double.self).map { Int64($0.rounded()) } ?? 0
                            AxisGridLine()
                            AxisValueLabel(Format.speed(speed))
                        }
                    }
                    .frame(height: 150)
                }

                Divider()

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 16) {
                    MetricView(title: "Downloaded", value: Format.bytes(torrent.downloaded), icon: "arrow.down")
                    MetricView(title: "Uploaded", value: Format.bytes(torrent.uploaded), icon: "arrow.up")
                    MetricView(title: "Size", value: Format.bytes(torrent.size), icon: "internaldrive")
                    MetricView(title: "Remaining", value: Format.bytes(torrent.size - torrent.completed), icon: "clock")
                    MetricView(title: "Ratio", value: String(format: "%.2f", torrent.ratio), icon: "arrow.triangle.2.circlepath")
                    MetricView(title: "Seeds", value: "\(torrent.seeds)", icon: "person.2.fill")
                    MetricView(title: "Peers", value: "\(torrent.leechers)", icon: "person")
                    MetricView(title: "ETA", value: Format.eta(torrent.eta), icon: "clock")
                }

                Divider()

                VStack(alignment: .leading, spacing: 8) {
                    Label("Save Location", systemImage: "folder")
                        .font(.subheadline.weight(.semibold))
                    Text(torrent.savePath.isEmpty ? "Not available" : torrent.savePath)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                    HStack {
                        Button("Reveal in Finder") { Reveal.inFinder(torrent) }
                        Button("Copy Path") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(torrent.savePath, forType: .string)
                        }
                        .disabled(torrent.savePath.isEmpty)
                    }
                    .controlSize(.small)
                }
            }
            .padding()
        }
    }
}

private struct MetricView: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit().weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
