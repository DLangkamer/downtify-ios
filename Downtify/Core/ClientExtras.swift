import Foundation

private func str(_ v: JSONValue?) -> String { v?.stringValue ?? "" }
private func int(_ v: JSONValue?) -> Int { Int(v?.doubleValue ?? 0) }
private func urlOf(_ v: JSONValue?) -> URL? {
    guard let s = v?.stringValue, !s.isEmpty else { return nil }
    return URL(string: s)
}
private func strings(_ v: JSONValue?) -> [String] { v?.arrayValue?.compactMap { $0.stringValue } ?? [] }

extension DowntifyClient {
    private func json(_ method: String, _ path: String, query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> JSONValue {
        let data = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let out = try await send(method, path, query: query, body: data)
        if out.isEmpty { return .null }
        return (try? JSONDecoder().decode(JSONValue.self, from: out)) ?? .null
    }

    // MARK: Descobrir

    /// Artistas sugeridos a partir da sua biblioteca (POST /api/discover).
    func discoverArtists(library: [[String: Any]]) async throws -> (artists: [DiscoverArtist], seeds: [String]) {
        let j = try await json("POST", "/api/discover", body: ["library": library])
        let artists = (j["artists"]?.arrayValue ?? []).map { a in
            DiscoverArtist(name: str(a["name"]), pictureURL: urlOf(a["picture_url"]), fans: int(a["fans"]), because: strings(a["because"]))
        }.filter { !$0.name.isEmpty }
        return (artists, strings(j["seeds"]))
    }

    /// Álbuns e playlists sugeridos (Deezer — resposta rápida) (POST /api/discover/collections/deezer).
    func discoverCollections(library: [[String: Any]], playlistNames: [String]) async throws -> (albums: [DiscoverAlbum], more: [DiscoverAlbum], playlists: [DiscoverPlaylist]) {
        let j = try await json("POST", "/api/discover/collections/deezer", body: ["library": library, "playlist_names": playlistNames])
        func album(_ a: JSONValue) -> DiscoverAlbum {
            DiscoverAlbum(key: str(a["key"]), name: str(a["name"]), artist: str(a["artist"]), year: str(a["year"]),
                          coverURL: urlOf(a["cover_url"]), url: a["url"]?.stringValue, because: strings(a["because"]), reason: str(a["reason"]))
        }
        let albums = (j["albums"]?.arrayValue ?? []).map(album).filter { !$0.name.isEmpty }
        let more = (j["more_albums"]?.arrayValue ?? []).map(album).filter { !$0.name.isEmpty }
        let playlists = (j["playlists"]?.arrayValue ?? []).map { p in
            DiscoverPlaylist(name: str(p["name"]), owner: str(p["owner"]), coverURL: urlOf(p["cover_url"]),
                             url: p["url"]?.stringValue, artist: str(p["artist"]), reason: str(p["reason"]))
        }.filter { !$0.name.isEmpty }
        return (albums, more, playlists)
    }

    /// Músicas parecidas (rádio do YouTube Music) (GET /api/similar/tracks).
    func similarTracks(artist: String, title: String?, limit: Int = 30) async throws -> [SongInfo] {
        var q = [URLQueryItem(name: "artist", value: artist), URLQueryItem(name: "limit", value: String(limit))]
        if let title, !title.isEmpty { q.append(URLQueryItem(name: "track", value: title)) }
        let j = try await json("GET", "/api/similar/tracks", query: q)
        return (j["tracks"]?.arrayValue ?? []).map { SongInfo(raw: $0) }
    }

    /// Onde comprar para apoiar o artista (GET /api/buy).
    func buyLinks(artist: String, title: String?, album: String?) async throws -> [BuyLink] {
        var q = [URLQueryItem(name: "artist", value: artist), URLQueryItem(name: "country", value: Locale.current.region?.identifier ?? "BR")]
        if let title, !title.isEmpty { q.append(URLQueryItem(name: "title", value: title)) }
        else if let album, !album.isEmpty { q.append(URLQueryItem(name: "album", value: album)) }
        let j = try await json("GET", "/api/buy", query: q)
        return (j["links"]?.arrayValue ?? []).map { l in
            BuyLink(store: str(l["store"]), label: str(l["label"]), url: str(l["url"]), match: l["match"]?.boolValue ?? false,
                    price: l["price"]?.doubleValue, currency: str(l["currency"]))
        }.filter { !$0.url.isEmpty }
    }

    // MARK: Prévia (faixa que ainda não está na biblioteca)

    /// video_id do YouTube de uma música da busca/similares.
    static func videoId(of song: SongInfo) -> String? {
        if let u = song.url, let comps = URLComponents(string: u), let v = comps.queryItems?.first(where: { $0.name == "v" })?.value, v.count == 11 { return v }
        if let id = song.raw["song_id"]?.stringValue, id.count == 11 { return id }
        return nil
    }

    func previewStreamURL(videoId: String, duration: Double?) -> URL? {
        var q = [URLQueryItem(name: "video_id", value: videoId)]
        if let d = duration, d > 0 { q.append(URLQueryItem(name: "duration", value: String(Int(d)))) }
        return makeURL("/api/stream/file", q)
    }

    // MARK: Podcasts

    func podcastShows() async throws -> [PodcastShow] {
        let j = try await json("GET", "/api/podcasts/shows")
        return (j.arrayValue ?? []).map(Self.show)
    }

    private static func show(_ s: JSONValue) -> PodcastShow {
        PodcastShow(id: int(s["id"]), name: str(s["name"]), author: str(s["author"]), description: str(s["description"]),
                    artworkURL: urlOf(s["artwork_url"]), episodeCount: int(s["episode_count"]), downloadedCount: int(s["downloaded_count"]))
    }

    func podcastEpisodes(showId: Int) async throws -> [PodcastEpisode] {
        let j = try await json("GET", "/api/podcasts/shows/\(showId)/episodes")
        return (j["episodes"]?.arrayValue ?? []).map(Self.episode)
    }

    private static func episode(_ e: JSONValue) -> PodcastEpisode {
        var date: Date?
        if let s = e["published_at"]?.stringValue { date = ISO8601DateFormatter().date(from: s) }
        let file = e["filename"]?.stringValue
        return PodcastEpisode(id: int(e["id"]), showId: int(e["show_id"]), title: str(e["title"]), description: str(e["description"]),
                              publishedAt: date, duration: e["duration_seconds"]?.doubleValue ?? 0,
                              filename: (file?.isEmpty == false) ? file : nil,
                              position: e["position_seconds"]?.doubleValue ?? 0, played: e["played"]?.boolValue ?? false)
    }

    func searchPodcasts(_ q: String) async throws -> [PodcastSearchResult] {
        let j = try await json("GET", "/api/podcasts/search", query: [URLQueryItem(name: "q", value: q)])
        return (j["results"]?.arrayValue ?? []).map {
            PodcastSearchResult(name: str($0["name"]), author: str($0["author"]), feedURL: str($0["feed_url"]), artworkURL: urlOf($0["artwork_url"]))
        }
    }

    /// Assinar exige a sessão de conta (Ajustes → Conta), pois o token do app não tem essa permissão.
    func subscribePodcast(_ r: PodcastSearchResult) async throws {
        _ = try await webJSON("POST", "/api/podcasts/subscribe", body: [
            "feed_url": r.feedURL, "name": r.name, "author": r.author, "artwork_url": r.artworkURL?.absoluteString ?? "", "source_url": r.feedURL
        ])
    }

    func downloadEpisode(id: Int) async throws -> PodcastEpisode {
        Self.episode(try await json("POST", "/api/podcasts/episodes/\(id)/download"))
    }

    func removeEpisode(id: Int) async throws {
        _ = try await webJSON("DELETE", "/api/podcasts/episodes/\(id)")
    }

    func saveEpisodePlayback(id: Int, position: Double, played: Bool) async {
        _ = try? await json("PUT", "/api/podcasts/episodes/\(id)/playback", body: ["position_seconds": position, "played": played])
    }

    /// Arquivo de um episódio baixado no servidor (GET /media/{caminho}).
    func mediaURL(path: String) -> URL? {
        let encoded = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        return makeURL("/media/" + encoded)
    }

    // MARK: Metadados

    /// Edita tags de uma faixa. `changes` aceita title, artist, album, album_artist, track_number, release_date, genre.
    func updateMetadata(trackId: String, changes: [String: Any], revision: String?) async throws {
        var body: [String: Any] = ["changes": changes]
        if let revision { body["revision"] = revision }
        let id = trackId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? trackId
        _ = try await json("PATCH", "/api/v1/tracks/\(id)/metadata", body: body)
    }
}

// MARK: - Sessão de conta (web), monitor e paradas

extension DowntifyClient {
    /// Entra com usuário e senha (cookie de sessão). Usado só para o que o token do app não permite.
    func webLogin() async throws {
        guard let u = webUsername, let p = webPassword else {
            throw APIError.http(403, "Ative os recursos de conta em Ajustes.")
        }
        guard let url = makeURL("/api/auth/login") else { throw APIError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["username": u, "password": p])
        let (data, resp) = try await webSession.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200..<300: return
        case 401: throw APIError.http(401, "Usuário ou senha incorretos.")
        case 409: throw APIError.http(409, "O servidor desativou o login por senha.")
        case 429: throw APIError.http(429, "Muitas tentativas. Espere um pouco e tente de novo.")
        default:
            let detail = (try? JSONDecoder().decode(JSONValue.self, from: data))?["detail"]?.stringValue ?? ""
            throw APIError.http(status, detail)
        }
    }

    /// Chamada com a sessão de conta (sem o token do app). Reentra sozinha se a sessão expirou.
    func webJSON(_ method: String, _ path: String, query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> JSONValue {
        guard hasAccountAccess else { throw APIError.http(403, "Este recurso precisa dos recursos de conta (Ajustes → Conta).") }
        for attempt in 0..<2 {
            guard let url = makeURL(path, query) else { throw APIError.invalidURL }
            var req = URLRequest(url: url)
            req.httpMethod = method
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let body {
                req.httpBody = try JSONSerialization.data(withJSONObject: body)
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
            let (data, resp) = try await webSession.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 && attempt == 0 { try await webLogin(); continue }
            guard (200..<300).contains(status) else {
                var detail = ""
                if let j = try? JSONDecoder().decode(JSONValue.self, from: data) {
                    detail = j["detail"]?.stringValue ?? j["detail"]?["message"]?.stringValue ?? ""
                } else if let t = String(data: data, encoding: .utf8) {
                    detail = String(t.prefix(160))
                }
                throw APIError.http(status, detail)
            }
            if data.isEmpty { return .null }
            return (try? JSONDecoder().decode(JSONValue.self, from: data)) ?? .null
        }
        throw APIError.unauthorized
    }

    // MARK: Monitor

    private static func watch(_ w: JSONValue) -> Watch {
        var date: Date?
        if let s = w["last_checked"]?.stringValue {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            date = f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
        }
        return Watch(id: int(w["id"]), name: str(w["name"]), kind: str(w["kind"]), url: str(w["url"]), source: str(w["source"]),
                     intervalMinutes: int(w["interval_minutes"]), enabled: w["enabled"]?.boolValue ?? true, lastChecked: date,
                     trackCount: int(w["last_track_count"]), releaseTypes: strings(w["release_types"]), newOnly: w["new_only"]?.boolValue ?? false)
    }

    /// Lista de monitores: leitura liberada ao token do app.
    func watches() async throws -> [Watch] {
        let j = try await json("GET", "/api/monitor/playlists")
        return (j.arrayValue ?? []).map(Self.watch).filter { $0.kind != "podcast" }
    }

    func addWatch(url: String, intervalMinutes: Int, releaseTypes: [String]?, newOnly: Bool) async throws -> Watch {
        var body: [String: Any] = ["url": url, "interval_minutes": intervalMinutes]
        if let releaseTypes { body["release_types"] = releaseTypes; body["new_only"] = newOnly }
        return Self.watch(try await webJSON("POST", "/api/monitor/playlists", body: body))
    }

    func updateWatch(id: Int, changes: [String: Any]) async throws -> Watch {
        Self.watch(try await webJSON("PATCH", "/api/monitor/playlists/\(id)", body: changes))
    }

    func deleteWatch(id: Int) async throws {
        _ = try await webJSON("DELETE", "/api/monitor/playlists/\(id)")
    }

    func checkWatch(id: Int) async throws -> Int {
        int(try await webJSON("POST", "/api/monitor/playlists/\(id)/check")["downloaded"])
    }

    func watchDetail(id: Int) async throws -> WatchDetail {
        let j = try await webJSON("GET", "/api/monitor/playlists/\(id)/tracks")
        var d = WatchDetail()
        d.missing = int(j["missing"])
        d.tracks = (j["tracks"]?.arrayValue ?? []).prefix(200).map {
            WatchTrack(id: str($0["file"]) + str($0["title"]), title: str($0["title"]), artist: str($0["artist"]),
                       outcome: str($0["watch"]?["outcome"]))
        }
        d.failures = (j["failures"]?.arrayValue ?? []).map {
            WatchFailure(name: str($0["name"]), artist: str($0["artists"]), error: str($0["error"]), attempts: int($0["attempts"]))
        }
        return d
    }

    /// Link do artista no YouTube Music a partir do nome (para "Seguir artista").
    func resolveArtistWatchURL(name: String) async throws -> String? {
        let j = try await webJSON("GET", "/api/monitor/artist-suggestions/resolve", query: [URLQueryItem(name: "name", value: name)])
        let u = str(j["url"])
        return u.isEmpty ? nil : u
    }

    // MARK: Paradas de sucesso (Deezer)

    func chart(limit: Int = 30) async throws -> ChartFeed {
        let j = try await json("GET", "/api/discover/chart", query: [URLQueryItem(name: "limit", value: String(limit))])
        var feed = ChartFeed()
        feed.songs = (j["tracks"]?.arrayValue ?? []).map { SongInfo(raw: $0) }
        feed.albums = (j["albums"]?.arrayValue ?? []).map {
            DiscoverAlbum(key: str($0["album_id"]), name: str($0["name"]), artist: str($0["artist"]), year: "",
                          coverURL: urlOf($0["cover_url"]), url: $0["url"]?.stringValue, because: [], reason: "chart")
        }
        feed.artists = (j["artists"]?.arrayValue ?? []).map {
            DiscoverArtist(name: str($0["name"]), pictureURL: urlOf($0["cover_url"]), fans: 0, because: [])
        }
        feed.playlists = (j["playlists"]?.arrayValue ?? []).map {
            DiscoverPlaylist(name: str($0["name"]), owner: str($0["owner"]), coverURL: urlOf($0["cover_url"]),
                             url: $0["url"]?.stringValue, artist: "", reason: "chart")
        }
        return feed
    }
}

// MARK: - Lançamentos que faltam (sessão de conta)

extension DowntifyClient {
    private static func job(_ j: JSONValue?) -> WantedJob? {
        guard let j, case .object = j else { return nil }
        return WantedJob(kind: str(j["kind"]), running: j["running"]?.boolValue ?? false, stopping: j["stopping"]?.boolValue ?? false,
                         done: int(j["done"]), total: int(j["total"]), current: str(j["current"]))
    }

    func wanted() async throws -> WantedFeed {
        let j = try await webJSON("GET", "/api/monitor/wanted")
        var feed = WantedFeed()
        feed.totalTracks = int(j["totals"]?["tracks"])
        feed.totalReleases = int(j["totals"]?["releases"])
        feed.job = Self.job(j["job"])
        feed.artists = (j["artists"]?.arrayValue ?? []).map { a in
            let rels = (a["releases"]?.arrayValue ?? []).map { r in
                WantedRelease(id: str(r["id"]), name: str(r["name"]), year: str(r["year"]), state: str(r["state"]),
                              have: int(r["have"]), total: int(r["total"]), checked: r["checked"]?.boolValue ?? false, coverURL: urlOf(r["cover_url"]))
            }
            return WantedArtist(watchId: int(a["watch"]?["id"]), name: str(a["watch"]?["name"]), releases: rels,
                                missingTracks: int(a["missing"]?["tracks"]), unchecked: int(a["unchecked"]), checking: a["checking"]?.boolValue ?? false)
        }
        return feed
    }

    func wantedJob() async throws -> WantedJob? {
        Self.job(try await webJSON("GET", "/api/monitor/wanted/job")["job"])
    }

    func wantedCheckAll() async throws { _ = try await webJSON("POST", "/api/monitor/wanted/check-all") }
    func wantedDownloadAll() async throws { _ = try await webJSON("POST", "/api/monitor/wanted/download-all") }
    func wantedStop() async throws { _ = try await webJSON("POST", "/api/monitor/wanted/stop") }

    /// "Baixar o que falta" de um artista (check completo do monitor).
    func downloadMissing(watchId: Int) async throws {
        _ = try await webJSON("POST", "/api/monitor/playlists/\(watchId)/releases/download-missing")
    }
}
