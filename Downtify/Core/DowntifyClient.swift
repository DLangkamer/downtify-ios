import Foundation

enum APIError: LocalizedError {
    case invalidURL
    case unauthorized
    case http(Int, String)
    case notDowntify
    case unsupportedAPI(Int)

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Endereço inválido."
        case .unauthorized: return "Sessão expirada ou dispositivo despareado. Entre novamente."
        case .http(let code, let msg):
            if !msg.isEmpty { return "Servidor respondeu \(code): \(msg)" }
            return "Servidor respondeu com erro \(code)."
        case .notDowntify: return "Esse endereço não parece ser um servidor Downtify."
        case .unsupportedAPI(let v): return "Servidor usa a API v\(v), mais nova que este app suporta."
        }
    }
}

/// Cliente da API mobile v1 do Downtify (docs/mobile-client-contract.md no repositório do servidor).
final class DowntifyClient {
    static let supportedAPIVersion = 1

    let baseURL: String            // sem barra no final
    let token: String?
    private let session: URLSession
    /// Login e senha para os recursos que o servidor só libera a contas ("web session"): monitor, assinar podcasts etc.
    var webUsername: String?
    var webPassword: String?
    let webSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = HTTPCookieStorage()
        cfg.httpCookieAcceptPolicy = .always
        cfg.timeoutIntervalForRequest = 60
        return URLSession(configuration: cfg)
    }()
    var hasAccountAccess: Bool { webUsername != nil && webPassword != nil }

    init(baseURL: String, token: String? = nil) {
        self.baseURL = baseURL
        self.token = token
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 60   // transcodificação pode demorar na primeira vez
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg)
    }

    /// Normaliza o que o usuário digitou: adiciona esquema e remove barra final.
    static func normalize(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") {
            let host = s.split(separator: "/").first.map(String.init) ?? s
            let isLocal = host.hasPrefix("localhost") || host.hasPrefix("192.168.") || host.hasPrefix("10.")
                || host.hasPrefix("172.") || host.hasSuffix(".local")
            s = (isLocal ? "http://" : "https://") + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        guard URL(string: s) != nil else { return nil }
        return s
    }

    var authHeaders: [String: String] {
        guard let token else { return [:] }
        return ["Authorization": "Bearer \(token)"]
    }

    private static func describe(_ v: JSONValue) -> String {
        if let s = v.stringValue { return s }
        if let m = v["message"]?.stringValue ?? v["code"]?.stringValue { return m }
        return ""
    }

    func makeURL(_ path: String, _ query: [URLQueryItem] = []) -> URL? {
        guard var comps = URLComponents(string: baseURL + path) else { return nil }
        if !query.isEmpty { comps.queryItems = query }
        return comps.url
    }

    // MARK: Transporte

    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil) async throws -> Data {
        guard let url = makeURL(path, query) else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = method
        for (k, v) in authHeaders { req.setValue(v, forHTTPHeaderField: k) }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 && token != nil { throw APIError.unauthorized }
        guard (200..<300).contains(status) else {
            var detail = ""
            if let json = try? JSONDecoder().decode(JSONValue.self, from: data) {
                detail = json["detail"]?.stringValue ?? json["message"]?.stringValue ?? ""
                if detail.isEmpty, let d = json["detail"] { detail = Self.describe(d) }
            } else if let text = String(data: data, encoding: .utf8) {
                detail = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
            }
            throw APIError.http(status, detail)
        }
        return data
    }

    private func get<T: Decodable>(_ path: String, query: [URLQueryItem] = [], as type: T.Type) async throws -> T {
        let data = try await send("GET", path, query: query)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func jsonBody(_ dict: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: dict)
    }

    // MARK: Servidor e autenticação

    func serverInfo() async throws -> ServerInfo {
        let info: ServerInfo
        do { info = try await get("/api/server/info", as: ServerInfo.self) }
        catch is DecodingError { throw APIError.notDowntify }
        guard info.product.lowercased().contains("downtify") else { throw APIError.notDowntify }
        guard info.apiVersion <= Self.supportedAPIVersion else { throw APIError.unsupportedAPI(info.apiVersion) }
        return info
    }

    func signIn(username: String, password: String, deviceName: String) async throws -> AuthResponse {
        let body = try jsonBody(["username": username, "password": password, "device_name": deviceName, "platform": "ios"])
        let data = try await send("POST", "/api/auth/token", body: body)
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    func pair(code: String, deviceName: String) async throws -> AuthResponse {
        let body = try jsonBody(["code": code, "device_name": deviceName, "platform": "ios"])
        let data = try await send("POST", "/api/auth/pair", body: body)
        return try JSONDecoder().decode(AuthResponse.self, from: data)
    }

    // MARK: Biblioteca

    func library(since: Int) async throws -> LibraryResponse {
        try await get("/api/v1/library", query: [URLQueryItem(name: "since", value: String(since))], as: LibraryResponse.self)
    }

    func playlists() async throws -> [PlaylistDTO] {
        try await get("/api/v1/playlists", as: [PlaylistDTO].self)
    }

    func likes() async throws -> [String] {
        let data = try await send("GET", "/api/v1/likes")
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        if let arr = json["track_ids"]?.arrayValue ?? json.arrayValue {
            return arr.compactMap { $0.stringValue }
        }
        return []
    }

    func setLike(trackId: String, liked: Bool) async throws {
        let body = try jsonBody(["track_id": trackId, "liked": liked])
        _ = try await send("PUT", "/api/v1/likes", body: body)
    }

    // MARK: Busca e pedidos de download

    func search(query: String) async throws -> [SongInfo] {
        let data = try await send("GET", "/api/songs/search", query: [URLQueryItem(name: "query", value: query)])
        let arr = try JSONDecoder().decode([JSONValue].self, from: data)
        return arr.map { SongInfo(raw: $0) }
    }

    func resolve(url: String) async throws -> ResolvedURL {
        let data = try await send("GET", "/api/url/resolve", query: [URLQueryItem(name: "url", value: url)])
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        return ResolvedURL(
            kind: json["kind"]?.stringValue ?? "track",
            name: json["name"]?.stringValue ?? "",
            subtitle: json["subtitle"]?.stringValue ?? "",
            coverURL: json["cover_url"]?.stringValue,
            tracks: (json["tracks"]?.arrayValue ?? []).map { SongInfo(raw: $0) }
        )
    }

    /// Pede ao servidor para baixar uma faixa (POST /api/download/url).
    func requestDownload(song: SongInfo, clientId: String) async throws {
        guard let url = song.url else { throw APIError.http(400, "Faixa sem link de origem.") }
        var obj: [String: JSONValue] = [:]
        if case .object(let o) = song.raw { obj = o }
        obj["skip_if_in_library"] = .bool(true)
        let body = try JSONEncoder().encode(JSONValue.object(obj))
        _ = try await send("POST", "/api/download/url",
                           query: [URLQueryItem(name: "url", value: url), URLQueryItem(name: "client_id", value: clientId)],
                           body: body)
    }

    /// Pede o download de várias faixas de uma vez (POST /api/download/batch).
    func requestBatch(songs: [SongInfo], playlistURL: String?, playlistName: String?, coverURL: String?, asAlbum: Bool) async throws {
        var dict: [String: JSONValue] = [
            "songs": .array(songs.map { $0.raw }),
            "as_album": .bool(asAlbum),
            "generate_m3u": .bool(true),
            "skip_if_in_library": .bool(true),
        ]
        if let playlistURL { dict["playlist_url"] = .string(playlistURL) }
        if let playlistName { dict["playlist_name"] = .string(playlistName) }
        if let coverURL { dict["cover_url"] = .string(coverURL) }
        let body = try JSONEncoder().encode(JSONValue.object(dict))
        _ = try await send("POST", "/api/download/batch", body: body)
    }

    func queue() async throws -> [QueueJob] {
        try await get("/api/queue", as: [QueueJob].self)
    }

    // MARK: Letras e volume

    func lyrics(trackId: String) async throws -> TrackLyrics? {
        let id = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        let data: Data
        do { data = try await send("GET", "/api/v1/tracks/\(id)/lyrics") }
        catch APIError.http(let code, _) where code == 404 { return nil }
        let json = try JSONDecoder().decode(JSONValue.self, from: data)
        var synced: [LyricLine] = []
        if case .string(let s)? = json["synced"] { synced = LRC.parse(s) }
        var plain: String?
        if case .string(let p)? = json["plain"], !p.isEmpty { plain = p }
        let result = TrackLyrics(synced: synced, plain: plain)
        return result.isEmpty ? nil : result
    }

    /// Ganho em dB para normalizar volume, só se o perfil estiver pronto (regras do contrato).
    func loudnessGain(trackId: String) async -> Double? {
        let id = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        guard let data = try? await send("GET", "/api/v1/tracks/\(id)/loudness"),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              json["state"]?.stringValue == "ready",
              json["algorithm_version"]?.doubleValue == 1,
              var gain = json["gain_db"]?.doubleValue else { return nil }
        gain = min(gain, 12)
        if let peak = json["true_peak_dbtp"]?.doubleValue { gain = min(gain, -1 - peak) }
        return gain
    }

    // MARK: Edição de playlists

    func playlistRequest(_ method: String, _ path: String, body: [String: Any], query: [URLQueryItem] = []) async throws {
        let data = try JSONSerialization.data(withJSONObject: body)
        _ = try await send(method, path, query: query, body: data)
    }

    // MARK: Reprodução

    func reportListen(trackId: String, playId: String) async {
        let formatter = ISO8601DateFormatter()
        guard let body = try? jsonBody(["track_id": trackId, "play_id": playId, "played_at": formatter.string(from: Date())]) else { return }
        _ = try? await send("POST", "/api/discover/listens", body: body)
    }

    func streamURL(for track: Track, transcode: TranscodeOption?, forDownload: Bool = false) -> URL {
        var q: [URLQueryItem] = []
        if let t = transcode {
            q.append(URLQueryItem(name: "format", value: t.format))
            q.append(URLQueryItem(name: "bitrate", value: String(t.bitrate)))
        }
        if forDownload { q.append(URLQueryItem(name: "download", value: "true")) }
        let encodedId = track.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? track.id
        return makeURL("/api/v1/tracks/\(encodedId)/stream", q) ?? URL(string: baseURL)!
    }

    func coverURL(trackId: String, size: Int) -> URL? {
        let encodedId = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        return makeURL("/api/v1/tracks/\(encodedId)/cover", [URLQueryItem(name: "size", value: String(size))])
    }

    func webSocketURL(clientId: String) -> URL? {
        guard var comps = URLComponents(string: baseURL + "/api/ws") else { return nil }
        comps.scheme = (comps.scheme == "https") ? "wss" : "ws"
        comps.queryItems = [URLQueryItem(name: "client_id", value: clientId)]
        return comps.url
    }
}
