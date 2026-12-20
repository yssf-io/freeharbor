import AppKit
import QBitAPI

@MainActor
enum Reveal {
    static func inFinder(_ torrent: Torrent) {
        let contentURL = URL(fileURLWithPath: torrent.contentPath, isDirectory: false)
        let saveURL = URL(fileURLWithPath: torrent.savePath, isDirectory: true)
        if !torrent.contentPath.isEmpty, FileManager.default.fileExists(atPath: contentURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([contentURL])
        }
        else if !torrent.savePath.isEmpty, FileManager.default.fileExists(atPath: saveURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([saveURL])
        }
    }
}
