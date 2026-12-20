import Foundation

/// An isolated WebAPI v2 session. All requests and RID state are serialized by the actor.
public actor QBitAPIClient {
    private var connection: ServerConnection
    private let session: URLSession
    private var synchronizer = MainDataSynchronizer()
    private var peerSynchronizer = PeerSynchronizer()
    private var activePeerHash: String?

    public init(connection: ServerConnection, session: URLSession? = nil) {
        self.connection = connection
        if let session {
            self.session = session
        }
        else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = true
            configuration.httpCookieAcceptPolicy = .always
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 30
            configuration.httpAdditionalHeaders = ["User-Agent": "FreeHarbor/1.0"]
            self.session = URLSession(configuration: configuration)
        }
    }

    public func updateConnection(_ connection: ServerConnection) {
        self.connection = connection
        synchronizer.reset()
        peerSynchronizer.reset()
        activePeerHash = nil
    }

    public func resetSync() {
        synchronizer.reset()
        peerSynchronizer.reset()
        activePeerHash = nil
    }

    public func login() async throws {
        let fields = [
            "username": connection.username,
            "password": connection.password
        ]
        let data: Data
        do {
            data = try await postForm("api/v2/auth/login", fields: fields)
        }
        catch let QBitAPIError.httpStatus(status, _) where status == 401 || status == 403 {
            throw QBitAPIError.authenticationFailed
        }
        let result = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        // WebAPI 5.3 and older return "Ok."; newer builds can return 204 with no body.
        guard result.isEmpty || result == "Ok." else {
            throw QBitAPIError.authenticationFailed
        }
    }

    public func logout() async throws {
        _ = try await postForm("api/v2/auth/logout", fields: [:])
    }

    public func syncMainData() async throws -> MainDataSnapshot {
        let rid = synchronizer.snapshot.rid
        let endpoint = connection.endpoint("api/v2/sync/maindata")
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "rid", value: String(rid))]
        guard let url = components?.url else {
            throw QBitAPIError.invalidBaseURL
        }

        let response: MainDataResponse = try await get(url)
        return synchronizer.apply(response)
    }

    public func addTorrent(
        url: String,
        savePath: String? = nil,
        category: String? = nil,
        tags: [String] = [],
        stopped: Bool = false
    ) async throws {
        var fields = ["urls": url, "stopped": stopped ? "true" : "false"]
        fields["savepath"] = savePath
        fields["category"] = category
        if !tags.isEmpty {
            fields["tags"] = tags.joined(separator: ",")
        }
        _ = try await postForm("api/v2/torrents/add", fields: fields)
    }

    public func addTorrent(
        fileURL: URL,
        savePath: String? = nil,
        category: String? = nil,
        tags: [String] = [],
        stopped: Bool = false
    ) async throws {
        var fields = ["stopped": stopped ? "true" : "false"]
        fields["savepath"] = savePath
        fields["category"] = category
        if !tags.isEmpty {
            fields["tags"] = tags.joined(separator: ",")
        }

        let file = MultipartFile(
            fieldName: "torrents",
            filename: fileURL.lastPathComponent,
            mimeType: "application/x-bittorrent",
            data: try Data(contentsOf: fileURL)
        )
        _ = try await postMultipart(path: "api/v2/torrents/add", fields: fields, file: file)
    }

    public func stopTorrents(hashes: [String]) async throws {
        _ = try await postForm("api/v2/torrents/stop", fields: ["hashes": hashes.joined(separator: "|")])
    }

    public func startTorrents(hashes: [String]) async throws {
        _ = try await postForm("api/v2/torrents/start", fields: ["hashes": hashes.joined(separator: "|")])
    }

    public func recheckTorrents(hashes: [String]) async throws {
        _ = try await postForm("api/v2/torrents/recheck", fields: ["hashes": hashes.joined(separator: "|")])
    }

    public func deleteTorrents(hashes: [String], deleteFiles: Bool = false) async throws {
        _ = try await postForm(
            "api/v2/torrents/delete",
            fields: [
                "hashes": hashes.joined(separator: "|"),
                "deleteFiles": deleteFiles ? "true" : "false"
            ]
        )
    }

    public func preferences() async throws -> Preferences {
        try await get(connection.endpoint("api/v2/app/preferences"))
    }

    public func setPreferences(_ update: PreferenceUpdate) async throws {
        let data = try JSONEncoder().encode(update)
        guard let json = String(data: data, encoding: .utf8) else {
            throw QBitAPIError.requestEncodingFailed
        }
        _ = try await postForm("api/v2/app/setPreferences", fields: ["json": json])
    }

    public func torrentFiles(hash: String) async throws -> [TorrentFile] {
        let url = try apiURL("api/v2/torrents/files", queryItems: [URLQueryItem(name: "hash", value: hash)])
        return try await get(url)
    }

    public func torrentTrackers(hash: String) async throws -> [TorrentTracker] {
        let url = try apiURL("api/v2/torrents/trackers", queryItems: [URLQueryItem(name: "hash", value: hash)])
        return try await get(url)
    }

    public func torrentPeers(hash: String) async throws -> PeerSnapshot {
        if activePeerHash != hash {
            activePeerHash = hash
            peerSynchronizer.reset()
        }
        let url = try apiURL(
            "api/v2/sync/torrentPeers",
            queryItems: [
                URLQueryItem(name: "hash", value: hash),
                URLQueryItem(name: "rid", value: String(peerSynchronizer.snapshot.rid))
            ]
        )
        let response: PeerResponse = try await get(url)
        return peerSynchronizer.apply(response)
    }

    public func setFilePriority(hash: String, fileIDs: [Int], priority: TorrentFilePriority) async throws {
        _ = try await postForm(
            "api/v2/torrents/filePrio",
            fields: [
                "hash": hash,
                "id": fileIDs.map(String.init).joined(separator: "|"),
                "priority": String(priority.rawValue)
            ]
        )
    }

    private func apiURL(_ path: String, queryItems: [URLQueryItem]) throws -> URL {
        var components = URLComponents(url: connection.endpoint(path), resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems
        guard let url = components?.url else {
            throw QBitAPIError.invalidBaseURL
        }
        return url
    }

    private func get<Response: Decodable>(_ url: URL) async throws -> Response {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let data = try await send(request)
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private func postForm(_ path: String, fields: [String: String]) async throws -> Data {
        guard let body = FormEncoding.encode(fields).data(using: .utf8) else {
            throw QBitAPIError.requestEncodingFailed
        }
        var request = postRequest(path, body: body)
        request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        return try await send(request)
    }

    private func postMultipart(path: String, fields: [String: String], file: MultipartFile) async throws -> Data {
        let boundary = "FreeHarbor-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            body.appendUTF8("--\(boundary)\r\n")
            body.appendUTF8("Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n")
            body.appendUTF8(value)
            body.appendUTF8("\r\n")
        }
        body.appendUTF8("--\(boundary)\r\n")
        let safeFilename = file.filename
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        body.appendUTF8("Content-Disposition: form-data; name=\"\(file.fieldName)\"; filename=\"\(safeFilename)\"\r\n")
        body.appendUTF8("Content-Type: \(file.mimeType)\r\n\r\n")
        body.append(file.data)
        body.appendUTF8("\r\n--\(boundary)--\r\n")

        var request = postRequest(path, body: body)
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        return try await send(request)
    }

    private func postRequest(_ path: String, body: Data) -> URLRequest {
        var request = URLRequest(url: connection.endpoint(path))
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue(connection.origin, forHTTPHeaderField: "Origin")
        request.setValue(connection.baseURL.absoluteString, forHTTPHeaderField: "Referer")
        return request
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw QBitAPIError.invalidResponse
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let message = String(decoding: data.prefix(2048), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            throw QBitAPIError.httpStatus(httpResponse.statusCode, message)
        }
        return data
    }
}

private struct MultipartFile {
    let fieldName: String
    let filename: String
    let mimeType: String
    let data: Data
}

private enum FormEncoding {
    static func encode(_ fields: [String: String]) -> String {
        fields.sorted(by: { $0.key < $1.key })
            .map { "\(escape($0.key))=\(escape($0.value))" }
            .joined(separator: "&")
    }

    private static func escape(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

private extension Data {
    mutating func appendUTF8(_ string: String) {
        append(Data(string.utf8))
    }
}
