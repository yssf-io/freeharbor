import AppKit
import SwiftUI

@MainActor
enum AppIconProvider {
    static var image: NSImage {
        if let bundleURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: bundleURL)
        {
            return icon
        }
        let devIconURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Views
            .deletingLastPathComponent() // QBitMac
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // macos-app
            .appendingPathComponent("Resources/AppIcon.icns")
        if let icon = NSImage(contentsOf: devIconURL) {
            return icon
        }
        return NSApplication.shared.applicationIconImage
    }
}

struct AboutView: View {
    static let windowID = "about-freeharbor"

    private let websiteURL = URL(string: "https://freeharbor.org")!
    private let qBittorrentURL = URL(string: "https://www.qbittorrent.org")!
    private let licenseURL = URL(string: "https://www.gnu.org/licenses/old-licenses/gpl-2.0.html")!

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: AppIconProvider.image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(width: 104, height: 104)
                .accessibilityLabel("FreeHarbor app icon")

            VStack(spacing: 4) {
                Text("FreeHarbor")
                    .font(.title2.weight(.bold))
                Text(versionDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }

            Link(destination: websiteURL) {
                Label("freeharbor.org", systemImage: "globe")
                    .font(.callout.weight(.medium))
            }

            Divider()
                .padding(.vertical, 2)

            VStack(spacing: 6) {
                Text("Powered by the upstream qBittorrent engine.")
                    .font(.callout.weight(.medium))
                Text("FreeHarbor is free and open-source software licensed under the GNU General Public License v2.0 or later (GPLv2+).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 12) {
                    Link("qBittorrent", destination: qBittorrentURL)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Link("GPLv2+ License", destination: licenseURL)
                }
                .font(.caption)
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(width: 360)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var versionDescription: String {
        let info = Bundle.main.infoDictionary
        let shortVersion = info?["CFBundleShortVersionString"] as? String ?? "0.3.1"
        let buildNumber = info?["CFBundleVersion"] as? String ?? "4"
        return "Version \(shortVersion) (\(buildNumber))"
    }
}
