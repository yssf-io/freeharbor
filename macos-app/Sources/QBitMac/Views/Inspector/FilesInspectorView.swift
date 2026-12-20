import QBitAPI
import SwiftUI

struct FilesInspectorView: View {
    let files: [TorrentFile]
    let onPriority: ([Int], TorrentFilePriority) -> Void

    private var nodes: [FileNode] {
        FileNode.makeTree(files: files)
    }

    var body: some View {
        if files.isEmpty {
            InspectorEmptyView(
                title: "No file information",
                systemImage: "doc.questionmark",
                description: "The file tree becomes available after qBittorrent downloads the torrent metadata."
            )
        }
        else {
            List {
                OutlineGroup(nodes, children: \.children) { node in
                    HStack(spacing: 8) {
                        Image(systemName: node.children == nil ? "doc" : "folder")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(node.name)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text("\(Format.bytes(node.size)) · \(Int(node.progress * 100))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Picker("Priority", selection: priorityBinding(for: node)) {
                            if node.priority == .mixed {
                                Text("Mixed").tag(TorrentFilePriority.mixed)
                            }
                            ForEach(selectablePriorities, id: \.self) { priority in
                                Text(priority.title).tag(priority)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 125)
                    }
                    .padding(.vertical, 3)
                }
            }
            .listStyle(.plain)
        }
    }

    private var selectablePriorities: [TorrentFilePriority] {
        [.ignored, .normal, .high, .maximum]
    }

    private func priorityBinding(for node: FileNode) -> Binding<TorrentFilePriority> {
        Binding(
            get: { node.priority },
            set: { priority in
                guard priority != .mixed else {
                    return
                }
                onPriority(node.fileIDs, priority)
            }
        )
    }
}

private struct FileNode: Identifiable {
    let id: String
    let name: String
    let children: [FileNode]?
    let fileIDs: [Int]
    let size: Int64
    let progress: Double
    let priority: TorrentFilePriority

    static func makeTree(files: [TorrentFile]) -> [FileNode] {
        let root = MutableFileNode(name: "", id: "")
        for file in files {
            let components = file.name.split(separator: "/").map(String.init)
            guard !components.isEmpty else {
                continue
            }
            var current = root
            var path = ""
            for directory in components.dropLast() {
                path += "/\(directory)"
                if let child = current.children[directory] {
                    current = child
                }
                else {
                    let child = MutableFileNode(name: directory, id: path)
                    current.children[directory] = child
                    current = child
                }
            }
            let filename = components[components.count - 1]
            let fileNode = MutableFileNode(name: filename, id: "\(path)/\(filename)#\(file.index)")
            fileNode.file = file
            current.children[filename] = fileNode
        }
        return root.children.values.map(\.frozen).sorted(by: Self.sort)
    }

    private static func sort(_ left: FileNode, _ right: FileNode) -> Bool {
        if (left.children == nil) != (right.children == nil) {
            return left.children != nil
        }
        return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
    }
}

private final class MutableFileNode {
    let name: String
    let id: String
    var file: TorrentFile?
    var children: [String: MutableFileNode] = [:]

    init(name: String, id: String) {
        self.name = name
        self.id = id
    }

    var frozen: FileNode {
        if let file {
            return FileNode(
                id: id,
                name: name,
                children: nil,
                fileIDs: [file.index],
                size: file.size,
                progress: file.progress,
                priority: file.priority
            )
        }

        let children = children.values.map(\.frozen).sorted(by: sortNodes)
        let size = children.reduce(Int64(0)) { $0 + $1.size }
        let weightedProgress = children.reduce(Double(0)) {
            $0 + ($1.progress * Double($1.size))
        }
        let progress = size > 0
            ? weightedProgress / Double(size)
            : children.reduce(0.0) { $0 + $1.progress } / Double(max(1, children.count))
        let priorities = Set(children.map(\.priority))
        return FileNode(
            id: id,
            name: name,
            children: children,
            fileIDs: children.flatMap(\.fileIDs),
            size: size,
            progress: progress,
            priority: priorities.count == 1 ? children[0].priority : .mixed
        )
    }

    private func sortNodes(_ left: FileNode, _ right: FileNode) -> Bool {
        if (left.children == nil) != (right.children == nil) {
            return left.children != nil
        }
        return left.name.localizedCaseInsensitiveCompare(right.name) == .orderedAscending
    }
}
