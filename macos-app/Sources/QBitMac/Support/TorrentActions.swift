import AppKit
import QBitAPI

@MainActor
enum TorrentActions {
    static func copyMagnetLink(_ torrent: Torrent) {
        let magnet: String
        if !torrent.magnetURI.isEmpty {
            magnet = torrent.magnetURI
        }
        else {
            var components = URLComponents()
            components.scheme = "magnet"
            components.queryItems = [
                URLQueryItem(name: "xt", value: "urn:btih:\(torrent.infoHashV1 ?? torrent.hash)"),
                URLQueryItem(name: "dn", value: torrent.name)
            ]
            magnet = components.string ?? ""
        }
        guard !magnet.isEmpty else {
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(magnet, forType: .string)
    }
}
