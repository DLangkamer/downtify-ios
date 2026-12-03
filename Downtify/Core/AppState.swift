import Foundation
import SwiftUI
import Network
import UIKit

struct AlbumGroup: Identifiable, Hashable {
    let id: String
    let name: String
    let artist: String
    let year: String
    var trackIds: [String]
}

struct ArtistGroup: Identifiable, Hashable {
    let id: String
    let name: String
    var trackIds: [String]
}

private struct LibraryCache: Codable {
    var cursor: Int
    var tracks: [Track]
    var version: Int?
}

private let libraryCacheVersion = 2

@MainActor
final class AppState: ObservableObject {
    /// Instância única: usada pelo app e pela cena do CarPlay.
    static let shared = AppState()

    // Sessão
    @Published private(set) var client: DowntifyClient?
    @Published private(set) var serverInfo: ServerInfo?
    @Published private(set) var username: String = ""

    // Biblioteca
    @Published private(set) var tracks: [String: Track] = [:]
    @Published private(set) var sortedTrackIds: [String] = []
    @Published private(set) var albums: [AlbumGroup] = []
    @Published private(set) var artists: [ArtistGroup] = []
    @Published private(set) var playlists: [PlaylistDTO] = []
    @Published private(set) var likedIds: [String] = []
    @Published private(set) var likedSet: Set<String> = []
    @Published private(set) var isSyncing = false

    // Pedidos de download ao servidor (fila em tempo real)
    @Published private(set) var queue: [QueueJob] = []
    @Published private(set) var dismissedJobIds: Set<String> = []

    // Início
    @Published private(set) var recentlyPlayed: [String] = []
    @Published private(set) var recentlyAddedIds: [String] = []
    @Published var selectedTab = 0
    private var keyIndex: [String: String] = [:]    // "titulo|artista" normalizado -> id
    private var fileIndex: [String: String] = [:]   // nome do arquivo -> id

    // Offline
    @Published private(set) var offlineIds: Set<String> = []
    @Published private(set) var downloadingIds: Set<String> = []
    @Published private(set) var downloadProgress: [String: Double] = [:]

    // Mensagens e preferências
    @Published var banner: String?
    @Published var cellularQuality: CellularQuality {
        didSet { UserDefaults.standard.set(cellularQuality.rawValue, forKey: "cellularQuality") }
    }
    @Published private(set) var isExpensive = false

    // Estatísticas locais de reprodução (para playlists inteligentes)
    struct PlayStat: Codable { var count: Int; var last: Double }
    private(set) var playStats: [String: PlayStat] = [:]

    // Offline automático
    @Published var autoOfflineLiked: Bool { didSet { saveAutoSettings(); syncAutoOffline() } }
    @Published var autoOfflinePlaylists: [String] { didSet { saveAutoSettings(); syncAutoOffline() } }
    @Published var autoOfflineLimitGB: Int { didSet { saveAutoSettings(); syncAutoOffline() } }   // 0 = sem limite
    @Published var autoOfflineWifiOnly: Bool { didSet { saveAutoSettings(); syncAutoOffline() } }
    @Published private(set) var autoManaged: Set<String> = []
    private var autoFailed: Set<String> = []
    @Published var wifiQuality: CellularQuality {
        didSet { UserDefaults.standard.set(wifiQuality.rawValue, forKey: "wifiQuality") }
    }
    @Published var normalizeVolume: Bool {
        didSet { UserDefaults.standard.set(normalizeVolume, forKey: "normalizeVolume") }
    }
    private var lyricsCache: [String: TrackLyrics] = [:]
    private var noLyrics: Set<String> = []

    let player: PlayerManager
    private let socket = SocketClient()
    private let monitor = NWPathMonitor()
    private let clientId: String
    private var cursor = 0
    private var offlineFiles: [String: String] = [:]   // trackId -> nome do arquivo

    init() {
        if let id = UserDefaults.standard.string(forKey: "clientId") {
            clientId = id
        } else {
            let id = UUID().uuidString
            UserDefaults.standard.set(id, forKey: "clientId")
            clientId = id
        }
        cellularQuality = CellularQuality(rawValue: UserDefaults.standard.string(forKey: "cellularQuality") ?? "") ?? .mp3_192
        let d = UserDefaults.standard
        autoOfflineLiked = d.bool(forKey: "autoOfflineLiked")
        autoOfflinePlaylists = d.stringArray(forKey: "autoOfflinePlaylists") ?? []
        autoOfflineLimitGB = d.object(forKey: "autoOfflineLimitGB") as? Int ?? 5
        autoOfflineWifiOnly = d.object(forKey: "autoOfflineWifiOnly") as? Bool ?? true
        autoManaged = Set(d.stringArray(forKey: "autoManaged") ?? [])
        if let data = d.data(forKey: "playStats"), let s = try? JSONDecoder().decode([String: PlayStat].self, from: data) { playStats = s }
        wifiQuality = CellularQuality(rawValue: UserDefaults.standard.string(forKey: "wifiQuality") ?? "") ?? .original
        normalizeVolume = UserDefaults.standard.object(forKey: "normalizeVolume") as? Bool ?? true
        player = PlayerManager()
        recentlyPlayed = UserDefaults.standard.stringArray(forKey: "recentlyPlayed") ?? []
        player.onTrackStarted = { [weak self] track in
            Task { @MainActor in self?.recordPlayed(track.id) }
        }

        player.sourceProvider = { [weak self] track in self?.playbackSource(for: track) }
        player.onHalfPlayed = { [weak self] track, playId in
            guard !track.isTransient else { return }
            Task { @MainActor in self?.countPlay(track.id) }
            Task { @MainActor in await self?.client?.reportListen(trackId: track.id, playId: playId) }
        }
        player.loudnessProvider = { [weak self] track in
            guard let self, !track.isTransient else { return nil }
            let enabled = await self.normalizeVolume
            let client = await self.client
            guard enabled, let client else { return nil }
            return await client.loudnessGain(trackId: track.id)
        }
        player.artworkProvider = { [weak self] track in
            guard let self, track.hasCover else { return nil }
            return await self.loadImage(trackId: track.id, size: 600)
        }

        DownloadService.shared.onProgress = { [weak self] id, p in
            Task { @MainActor in self?.downloadProgress[id] = p }
        }
        DownloadService.shared.onFinished = { [weak self] id, fileName in
            Task { @MainActor in self?.finishOfflineDownload(id: id, fileName: fileName) }
        }
        DownloadService.shared.restore { [weak self] ids in
            Task { @MainActor in ids.forEach { self?.downloadingIds.insert($0) } }
        }

        monitor.pathUpdateHandler = { [weak self] path in
            let expensive = path.isExpensive
            Task { @MainActor in self?.isExpensive = expensive }
        }
        monitor.start(queue: DispatchQueue(label: "downtify.netmon"))

        Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.saveEpisodeProgress() }
        }

        loadOfflineIndex()
        restoreSession()
    }

    // MARK: - Sessão

    private func restoreSession() {
        guard let base = UserDefaults.standard.string(forKey: "baseURL"), let token = Keychain.get("token") else { return }
        username = UserDefaults.standard.string(forKey: "username") ?? ""
        client = DowntifyClient(baseURL: base, token: token)
        loadCache()
        loadAccount()
        startRealtime()
        Task { await syncAll() }
    }

    /// Verifica o endereço e devolve um cliente sem credenciais mais as informações do servidor.
    func probe(address: String) async throws -> (DowntifyClient, ServerInfo) {
        guard let base = DowntifyClient.normalize(address) else { throw APIError.invalidURL }
        let c = DowntifyClient(baseURL: base)
        let info = try await c.serverInfo()
        return (c, info)
    }

    func signIn(address: String, username: String, password: String) async throws {
        let (c, info) = try await probe(address: address)
        let auth = try await c.signIn(username: username, password: password, deviceName: UIDevice.current.name)
        activate(base: c.baseURL, token: auth.token, info: info, username: auth.user?.username ?? username)
    }

    func pair(address: String, code: String) async throws {
        let (c, info) = try await probe(address: address)
        let auth = try await c.pair(code: code, deviceName: UIDevice.current.name)
        activate(base: c.baseURL, token: auth.token, info: info, username: auth.user?.username ?? "")
    }

    private func activate(base: String, token: String, info: ServerInfo, username: String) {
        UserDefaults.standard.set(base, forKey: "baseURL")
        UserDefaults.standard.set(username, forKey: "username")
        Keychain.set(token, for: "token")
        self.username = username
        serverInfo = info
        client = DowntifyClient(baseURL: base, token: token)
        accountEnabled = false
        cursor = 0
        tracks = [:]
        rebuildIndexes()
        startRealtime()
        Task { await syncAll() }
    }

    func signOut(reason: String? = nil) {
        socket.disconnect()
        player.stop()
        client = nil
        serverInfo = nil
        Keychain.remove("token")
        Keychain.remove("webUser")
        Keychain.remove("webPass")
        accountEnabled = false
        UserDefaults.standard.removeObject(forKey: "baseURL")
        tracks = [:]
        playlists = []
        likedIds = []
        likedSet = []
        queue = []
        cursor = 0
        rebuildIndexes()
        try? FileManager.default.removeItem(at: cacheURL)
        banner = reason
    }

    func handle(_ error: Error) {
        if case APIError.unauthorized = error {
            signOut(reason: "Este dispositivo foi despareado do servidor. Entre novamente.")
        } else if (error as? URLError)?.code == .cancelled {
            return
        } else {
            banner = error.localizedDescription
        }
    }

    func appBecameActive() {
        guard client != nil else { return }
        if !socket.isConnected { startRealtime() }
        Task { await syncAll() }
    }

    // MARK: - Tempo real

    private func startRealtime() {
        guard let client, let url = client.webSocketURL(clientId: clientId) else { return }
        socket.onMessage = { [weak self] data in
            Task { @MainActor in self?.handleSocket(data) }
        }
        socket.onUnauthorized = { [weak self] in
            Task { @MainActor in self?.signOut(reason: "Este dispositivo foi despareado do servidor. Entre novamente.") }
        }
        socket.connect(url: url, headers: client.authHeaders)
    }

    private func handleSocket(_ data: Data) {
        guard let v = try? JSONDecoder().decode(JSONValue.self, from: data) else { return }
        if let type = v["type"]?.stringValue {
            switch type {
            case "library_changed": Task { await syncLibrary() }
            case "playlists_changed": Task { await loadPlaylists() }
            case "likes": Task { await loadLikes() }
            case "queue_reload": Task { await loadQueue() }
            default: break
            }
            return
        }
        // Sem "type": é um evento de progresso de download.
        if v["song"] != nil, let job = try? JSONDecoder().decode(QueueJob.self, from: data) {
            upsert(job)
        }
    }

    private func upsert(_ job: QueueJob) {
        if let i = queue.firstIndex(where: { $0.id == job.id }) {
            queue[i] = job
        } else {
            queue.append(job)
        }
    }

    // MARK: - Sincronização

    func syncAll() async {
        if let client, let info = try? await client.serverInfo() { serverInfo = info }
        await syncLibrary()
        await loadPlaylists()
        await loadLikes()
        await loadQueue()
    }

    func syncLibrary(force: Bool = false) async {
        guard let client, !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let resp = try await client.library(since: force ? 0 : cursor)
            if resp.full || force {
                var map: [String: Track] = [:]
                for t in resp.tracks { map[t.id] = t }
                tracks = map
            } else {
                for t in resp.tracks { tracks[t.id] = t }
                for id in resp.deleted { tracks.removeValue(forKey: id) }
            }
            cursor = resp.cursor
            rebuildIndexes()
            saveCache()
        } catch {
            handle(error)
        }
    }

    func loadPlaylists() async {
        guard let client else { return }
        do { playlists = try await client.playlists(); syncAutoOffline() } catch { handle(error) }
    }

    func loadLikes() async {
        guard let client else { return }
        do {
            likedIds = try await client.likes()
            likedSet = Set(likedIds)
            syncAutoOffline()
        } catch { handle(error) }
    }

    func loadQueue() async {
        guard let client else { return }
        do {
            let jobs = try await client.queue()
            // Mantém os recém-concluídos que o servidor já não lista, para a pessoa ver o resultado.
            let recent = queue.filter { old in
                (old.status == "done" || old.status == "error") && !jobs.contains(where: { $0.id == old.id })
            }
            queue = jobs + recent
        } catch { handle(error) }
    }

    func toggleLike(_ trackId: String) {
        guard let client else { return }
        let liked = !likedSet.contains(trackId)
        if liked { likedIds.insert(trackId, at: 0); likedSet.insert(trackId) }
        else { likedIds.removeAll { $0 == trackId }; likedSet.remove(trackId) }
        Task {
            do { try await client.setLike(trackId: trackId, liked: liked) }
            catch { handle(error); await loadLikes() }
        }
    }

    // MARK: - Prévias, similares e podcasts

    /// Toca uma música que ainda não está na biblioteca (stream direto do servidor).
    func playPreview(_ song: SongInfo, queue: [SongInfo]? = nil) {
        func make(_ s: SongInfo) -> Track? {
            // Prévia de 30 s do Deezer (paradas) ou áudio completo via servidor (YouTube).
            if let p = s.raw["preview_url"]?.stringValue, p.hasPrefix("https://") {
                return Track.transient(id: "preview:dz-\(s.id)", file: p, title: s.title, artist: s.artist, album: s.album, duration: 30)
            }
            guard let vid = DowntifyClient.videoId(of: s) else { return nil }
            return Track.transient(id: "preview:\(vid)", file: vid, title: s.title, artist: s.artist, album: s.album, duration: s.duration ?? 0)
        }
        let list = (queue ?? [song]).compactMap(make)
        guard !list.isEmpty, let first = make(song) else { banner = "Esta música não tem prévia disponível."; return }
        player.play(list, startAt: list.firstIndex { $0.id == first.id } ?? 0)
    }

    func playEpisode(_ ep: PodcastEpisode, show: PodcastShow) {
        guard let file = ep.filename else { banner = "Baixe o episódio no servidor primeiro."; return }
        let t = Track.transient(id: "podcast:\(ep.id)", file: file, title: ep.title, artist: show.name, album: show.name, duration: ep.duration)
        player.play([t])
        if ep.position > 10 && !ep.played {
            let pos = ep.position
            Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if self.player.current?.id == t.id { self.player.seek(to: pos) }
            }
        }
    }

    /// Salva a posição do episódio que está tocando (chamado a cada ~15 s).
    func saveEpisodeProgress() {
        guard let t = player.current, t.id.hasPrefix("podcast:"), let id = Int(t.id.dropFirst("podcast:".count)), let client else { return }
        let pos = player.position, played = player.duration > 0 && pos / player.duration > 0.95
        Task { await client.saveEpisodePlayback(id: id, position: pos, played: played) }
    }

    /// Pares nome/quantidades enviados ao servidor para sugerir artistas novos.
    func libraryArtistsPayload() -> [[String: Any]] {
        artists.map { a in
            ["name": a.name, "tracks": a.trackIds.count, "liked": a.trackIds.filter { likedSet.contains($0) }.count]
        }
    }

    // MARK: - Conta (monitor, assinar podcasts)

    @Published private(set) var accountEnabled = false

    /// Guarda usuário e senha no Keychain e confirma o login. Lança erro se a senha estiver errada.
    func enableAccount(username: String, password: String) async throws {
        guard let client else { return }
        client.webUsername = username
        client.webPassword = password
        do { try await client.webLogin() }
        catch { client.webUsername = nil; client.webPassword = nil; throw error }
        Keychain.set(username, for: "webUser")
        Keychain.set(password, for: "webPass")
        accountEnabled = true
    }

    func disableAccount() {
        Keychain.remove("webUser")
        Keychain.remove("webPass")
        client?.webUsername = nil
        client?.webPassword = nil
        accountEnabled = false
    }

    private func loadAccount() {
        if let u = Keychain.get("webUser"), let p = Keychain.get("webPass") {
            client?.webUsername = u
            client?.webPassword = p
            accountEnabled = true
        } else {
            accountEnabled = false
        }
    }

    /// Passa a seguir um artista (monitor): o servidor baixa lançamentos novos.
    func followArtist(_ name: String) async {
        guard let client else { return }
        guard accountEnabled else { banner = "Ative os recursos de conta em Ajustes para seguir artistas."; return }
        do {
            guard let url = try await client.resolveArtistWatchURL(name: name) else {
                banner = "Não achei um artista único chamado “\(name)” no YouTube Music. Adicione pelo link em Monitor."
                return
            }
            _ = try await client.addWatch(url: url, intervalMinutes: 360, releaseTypes: nil, newOnly: true)
            banner = "Seguindo \(name): lançamentos novos serão baixados."
        } catch APIError.http(let code, _) where code == 409 {
            banner = "Você já segue \(name)."
        } catch { banner = friendlyAccountError(error) }
    }

    func friendlyAccountError(_ error: Error) -> String {
        if case APIError.http(let code, let msg) = error {
            if code == 401 { return "Usuário ou senha da conta mudaram. Ative os recursos de conta de novo em Ajustes." }
            if code == 403 { return msg.isEmpty ? "O servidor não permitiu esta ação para a sua conta." : msg }
        }
        return error.localizedDescription
    }

    // MARK: - Metadados

    /// Devolve a mensagem de erro, ou nil se salvou.
    func updateMetadata(_ track: Track, changes: [String: Any]) async -> String? {
        guard let client else { return "Sem conexão." }
        do {
            try await client.updateMetadata(trackId: track.id, changes: changes, revision: track.revision)
            await syncLibrary()
            return nil
        } catch APIError.http(let code, _) where code == 409 {
            await syncLibrary()
            return "A faixa foi alterada em outro lugar. Reabra e tente de novo."
        } catch APIError.http(let code, _) where code == 403 {
            return "O servidor não permitiu editar esta faixa."
        } catch { return error.localizedDescription }
    }

    // MARK: - Timer de dormir

    @Published private(set) var sleepEndsAt: Date?
    private var sleepTask: Task<Void, Never>?

    func setSleepTimer(minutes: Int?) {
        sleepTask?.cancel()
        guard let minutes else { sleepEndsAt = nil; return }
        sleepEndsAt = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(minutes) * 60_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.player.isPlaying { self.player.pause() }
            self.sleepEndsAt = nil
            self.banner = "Timer de dormir: música pausada."
        }
    }

    // MARK: - Letras

    func loadLyrics(for trackId: String) async -> TrackLyrics? {
        if trackId.hasPrefix("preview:") || trackId.hasPrefix("podcast:") { return nil }
        if let hit = lyricsCache[trackId] { return hit }
        if noLyrics.contains(trackId) { return nil }
        guard let client else { return nil }
        do {
            if let l = try await client.lyrics(trackId: trackId) {
                lyricsCache[trackId] = l
                return l
            }
            noLyrics.insert(trackId)
        } catch {
            // Falha de rede: não grava como "sem letra" para tentar de novo depois.
        }
        return nil
    }

    // MARK: - Edição de playlists

    var canEditPlaylists: Bool { serverInfo?.capabilities.playlistEditing ?? true }
    var canDeletePlaylists: Bool { serverInfo?.capabilities.playlistDelete ?? true }

    /// Playlists manuais do usuário (as únicas que aceitam inclusão de faixas).
    var editablePlaylists: [PlaylistDTO] { playlists.filter { $0.manual && !$0.liked && ($0.mine || $0.owner == nil) } }

    @discardableResult
    func createPlaylist(name: String) async -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client, !n.isEmpty else { return false }
        do {
            try await client.playlistRequest("POST", "/api/v1/playlists", body: ["name": n])
            await loadPlaylists()
            return true
        } catch { handle(error); return false }
    }

    func renamePlaylist(_ name: String, to newName: String) async {
        let n = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client, !n.isEmpty, n != name else { return }
        do {
            try await client.playlistRequest("POST", "/api/v1/playlists/rename", body: ["name": name, "new_name": n])
            await loadPlaylists()
        } catch { handle(error) }
    }

    func deletePlaylist(_ name: String) async {
        guard let client else { return }
        do {
            try await client.playlistRequest("DELETE", "/api/v1/playlists", body: [:], query: [URLQueryItem(name: "name", value: name)])
            await loadPlaylists()
        } catch { handle(error) }
    }

    func addToPlaylist(_ name: String, trackIds: [String]) async {
        guard let client, !trackIds.isEmpty else { return }
        do {
            try await client.playlistRequest("POST", "/api/v1/playlists/tracks", body: ["name": name, "add": trackIds])
            await loadPlaylists()
            banner = "Adicionada a “\(name)”."
        } catch { handle(error) }
    }

    func reorderPlaylist(_ name: String, trackIds: [String]) async {
        guard let client else { return }
        do {
            try await client.playlistRequest("PUT", "/api/v1/playlists/order", body: ["name": name, "track_ids": trackIds])
            await loadPlaylists()
        } catch { handle(error); await loadPlaylists() }
    }

    /// Remove uma ocorrência específica (posição `occurrence` do mesmo id dentro da playlist).
    func removeFromPlaylist(_ name: String, trackId: String, occurrence: Int) async {
        guard let client else { return }
        do {
            let entry: [String: Any] = ["track_id": trackId, "occurrence": occurrence]
            try await client.playlistRequest("POST", "/api/v1/playlists/tracks", body: ["name": name, "remove_entries": [entry]])
            await loadPlaylists()
        } catch { handle(error) }
    }

    // MARK: - Pedidos de download ao servidor

    func requestDownload(_ song: SongInfo) async {
        guard let client else { return }
        dismissedJobIds.remove(song.id)
        do {
            try await client.requestDownload(song: song, clientId: clientId)
            banner = "Pedido enviado: \(song.title)"
            await loadQueue()
        } catch {
            handle(error)
        }
    }

    func requestBatch(_ resolved: ResolvedURL, sourceURL: String) async {
        guard let client else { return }
        do {
            try await client.requestBatch(songs: resolved.tracks, playlistURL: sourceURL, playlistName: resolved.name,
                                          coverURL: resolved.coverURL, asAlbum: resolved.kind == "album")
            banner = "\(resolved.tracks.count) faixas pedidas: \(resolved.name)"
            await loadQueue()
        } catch {
            handle(error)
        }
    }

    // MARK: - Início, fila e correspondência com a biblioteca

    func recordPlayed(_ id: String) {
        guard !id.hasPrefix("preview:"), !id.hasPrefix("podcast:") else { return }
        recentlyPlayed.removeAll { $0 == id }
        recentlyPlayed.insert(id, at: 0)
        if recentlyPlayed.count > 40 { recentlyPlayed = Array(recentlyPlayed.prefix(40)) }
        UserDefaults.standard.set(recentlyPlayed, forKey: "recentlyPlayed")
        var st = playStats[id] ?? PlayStat(count: 0, last: 0)
        st.last = Date().timeIntervalSince1970
        playStats[id] = st
        savePlayStats()
    }

    func countPlay(_ id: String) {
        var st = playStats[id] ?? PlayStat(count: 0, last: Date().timeIntervalSince1970)
        st.count += 1
        playStats[id] = st
        savePlayStats()
    }

    private func savePlayStats() {
        if let data = try? JSONEncoder().encode(playStats) { UserDefaults.standard.set(data, forKey: "playStats") }
        objectWillChange.send()
    }

    // MARK: - Playlists inteligentes (locais)

    enum SmartList: String, CaseIterable, Identifiable {
        case mostPlayed, rediscover, neverPlayed, addedWeek, addedMonth
        var id: String { rawValue }
        var title: String {
            switch self {
            case .mostPlayed: return "Mais tocadas"
            case .rediscover: return "Redescubra"
            case .neverPlayed: return "Nunca ouvidas"
            case .addedWeek: return "Novas da semana"
            case .addedMonth: return "Novas do mês"
            }
        }
        var icon: String {
            switch self {
            case .mostPlayed: return "flame.fill"
            case .rediscover: return "arrow.counterclockwise.circle.fill"
            case .neverPlayed: return "sparkle.magnifyingglass"
            case .addedWeek: return "calendar.badge.plus"
            case .addedMonth: return "calendar"
            }
        }
        var subtitle: String {
            switch self {
            case .mostPlayed: return "O que você mais ouve"
            case .rediscover: return "Curtidas que você não toca há tempos"
            case .neverPlayed: return "Na biblioteca, ainda sem play"
            case .addedWeek: return "Adicionadas nos últimos 7 dias"
            case .addedMonth: return "Adicionadas nos últimos 30 dias"
            }
        }
    }

    func smartIds(_ list: SmartList) -> [String] {
        let now = Date().timeIntervalSince1970
        switch list {
        case .mostPlayed:
            return playStats.filter { $0.value.count > 0 && tracks[$0.key] != nil }
                .sorted { ($0.value.count, $0.value.last) > ($1.value.count, $1.value.last) }
                .prefix(100).map { $0.key }
        case .rediscover:
            let cutoff = now - 30 * 86400
            let cands = likedIds.filter { tracks[$0] != nil && (playStats[$0]?.last ?? 0) < cutoff }
            return Array(cands.shuffled().prefix(100))
        case .neverPlayed:
            let played = Set(playStats.keys).union(recentlyPlayed)
            return sortedTrackIds.filter { !played.contains($0) }
                .sorted { (tracks[$0]?.added ?? 0) > (tracks[$1]?.added ?? 0) }
                .prefix(300).map { $0 }
        case .addedWeek, .addedMonth:
            let cutoff = Int(now) - (list == .addedWeek ? 7 : 30) * 86400
            return tracks.values.filter { $0.added >= cutoff }.sorted { $0.added > $1.added }.prefix(300).map { $0.id }
        }
    }

    // MARK: - Offline automático

    private func saveAutoSettings() {
        let d = UserDefaults.standard
        d.set(autoOfflineLiked, forKey: "autoOfflineLiked")
        d.set(autoOfflinePlaylists, forKey: "autoOfflinePlaylists")
        d.set(autoOfflineLimitGB, forKey: "autoOfflineLimitGB")
        d.set(autoOfflineWifiOnly, forKey: "autoOfflineWifiOnly")
    }

    private func saveAutoManaged() { UserDefaults.standard.set(Array(autoManaged), forKey: "autoManaged") }

    func isAutoOffline(playlist name: String) -> Bool { autoOfflinePlaylists.contains(name) }

    func setAutoOffline(playlist name: String, on: Bool) {
        if on { if !autoOfflinePlaylists.contains(name) { autoOfflinePlaylists.append(name) } }
        else { autoOfflinePlaylists.removeAll { $0 == name } }
    }

    /// Mantém no iPhone as músicas das fontes escolhidas, respeitando o limite de espaço.
    /// Baixa em lotes e se chama de novo quando um lote termina.
    func syncAutoOffline() {
        guard client != nil, !tracks.isEmpty, !isSyncing else { return }
        if autoOfflineWifiOnly && isExpensive { return }

        var desired: [String] = []
        if autoOfflineLiked { desired += likedIds }
        for name in autoOfflinePlaylists { desired += playlists.first { $0.name == name }?.trackIds ?? [] }
        var seen = Set<String>()
        desired = desired.filter { tracks[$0] != nil && seen.insert($0).inserted }

        // Espaço já ocupado por downloads manuais conta contra o limite.
        let limit = Int64(autoOfflineLimitGB) * 1_000_000_000
        var used: Int64 = offlineIds.subtracting(autoManaged).reduce(0) { $0 + Int64(tracks[$1]?.size ?? 0) }
        var chosen: [String] = []
        for id in desired {
            if offlineIds.contains(id) && !autoManaged.contains(id) { continue }   // já baixada à mão
            let size = Int64(tracks[id]?.size ?? 0)
            if limit > 0 && used + size > limit { break }
            used += size
            chosen.append(id)
        }
        let chosenSet = Set(chosen)

        // Tira o que saiu das fontes (só o que o automático baixou).
        for id in autoManaged where !chosenSet.contains(id) {
            removeOffline(id)
            autoManaged.remove(id)
        }
        // Baixa o que falta, em lotes de 40.
        var started = 0
        for id in chosen where !offlineIds.contains(id) && !downloadingIds.contains(id) && !autoFailed.contains(id) {
            guard started < 40, let t = tracks[id] else { break }
            autoManaged.insert(id)
            downloadOffline(t)
            started += 1
        }
        for id in chosen where offlineIds.contains(id) { autoManaged.insert(id) }
        saveAutoManaged()
    }

    var autoManagedBytes: Int64 {
        autoManaged.reduce(0) { $0 + Int64(offlineFiles[$1].flatMap { f in
            (try? FileManager.default.attributesOfItem(atPath: DownloadService.offlineDir.appendingPathComponent(f).path)[.size] as? NSNumber)?.int64Value
        } ?? 0) }
    }

    /// Chave para reconhecer a mesma música da busca dentro da biblioteca (ignora acentos, maiúsculas, "(feat…)").
    static func matchKey(title: String, artist: String) -> String {
        func norm(_ s: String) -> String {
            var out = ""
            for u in s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).unicodeScalars
            where CharacterSet.alphanumerics.contains(u) { out.unicodeScalars.append(u) }
            return out
        }
        let firstArtist = artist.components(separatedBy: CharacterSet(charactersIn: ",;&/")).first ?? artist
        let cleanTitle = title.replacingOccurrences(of: "\\s*[\\(\\[].*?[\\)\\]]", with: "", options: .regularExpression)
        return norm(cleanTitle) + "|" + norm(firstArtist)
    }

    func libraryTrack(title: String, artist: String) -> Track? {
        guard let id = keyIndex[Self.matchKey(title: title, artist: artist)] else { return nil }
        return tracks[id]
    }

    func libraryTrack(filename: String?) -> Track? {
        guard let filename, !filename.isEmpty, let id = fileIndex[(filename as NSString).lastPathComponent] else { return nil }
        return tracks[id]
    }

    func job(for song: SongInfo) -> QueueJob? { queue.first { $0.id == song.id } }

    func clearFinished() {
        for j in queue where j.status == "done" || j.status == "error" { dismissedJobIds.insert(j.id) }
    }

    func retry(_ job: QueueJob) async { await requestDownload(job.song) }

    // MARK: - Reprodução e imagens

    private func playbackSource(for track: Track) -> (URL, [String: String])? {
        if let local = localURL(for: track.id) { return (local, [:]) }
        guard let client else { return nil }
        if track.id.hasPrefix("preview:") {
            if track.file.hasPrefix("https://"), let u = URL(string: track.file) { return (u, [:]) }
            guard let u = client.previewStreamURL(videoId: track.file, duration: track.duration) else { return nil }
            return (u, client.authHeaders)
        }
        if track.id.hasPrefix("podcast:") {
            guard let u = client.mediaURL(path: track.file) else { return nil }
            return (u, client.authHeaders)
        }
        var option: TranscodeOption?
        if trackNeedsTranscode(track) {
            option = TranscodeOption(format: "mp3", bitrate: 192)
        } else if isExpensive {
            option = cellularQuality.option
        } else {
            option = wifiQuality.option
        }
        return (client.streamURL(for: track, transcode: option), client.authHeaders)
    }

    func coverURL(trackId: String, size: Int) -> URL? { client?.coverURL(trackId: trackId, size: size) }
    var authHeaders: [String: String] { client?.authHeaders ?? [:] }

    func loadImage(trackId: String, size: Int) async -> UIImage? {
        guard let url = coverURL(trackId: trackId, size: size) else { return nil }
        return await ImageLoader.shared.load(url, headers: authHeaders)
    }

    func tracks(for ids: [String]) -> [Track] { ids.compactMap { tracks[$0] } }

    // MARK: - Offline

    private func loadOfflineIndex() {
        let dir = DownloadService.offlineDir
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        var map: [String: String] = [:]
        for f in files where !f.hasPrefix(".") {
            map[(f as NSString).deletingPathExtension] = f
        }
        offlineFiles = map
        offlineIds = Set(map.keys)
    }

    func localURL(for id: String) -> URL? {
        guard let f = offlineFiles[id] else { return nil }
        let url = DownloadService.offlineDir.appendingPathComponent(f)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func downloadOffline(_ track: Track) {
        guard let client, offlineFiles[track.id] == nil, !downloadingIds.contains(track.id) else { return }
        var option: TranscodeOption?
        var ext = (track.file as NSString).pathExtension.lowercased()
        if trackNeedsTranscode(track) { option = TranscodeOption(format: "mp3", bitrate: 192); ext = "mp3" }
        if ext.isEmpty || ext.count > 5 { ext = "m4a" }
        var req = URLRequest(url: client.streamURL(for: track, transcode: option, forDownload: true))
        for (k, v) in client.authHeaders { req.setValue(v, forHTTPHeaderField: k) }
        downloadingIds.insert(track.id)
        downloadProgress[track.id] = 0
        DownloadService.shared.enqueue(id: track.id, ext: ext, request: req)
    }

    func downloadOffline(ids: [String]) {
        let list = ids.compactMap { tracks[$0] }
        list.forEach { downloadOffline($0) }
        if !list.isEmpty { banner = "Baixando \(list.count) faixas para ouvir offline…" }
    }

    private func finishOfflineDownload(id: String, fileName: String?) {
        downloadingIds.remove(id)
        downloadProgress.removeValue(forKey: id)
        if let fileName {
            offlineFiles[id] = fileName
            offlineIds.insert(id)
        } else if autoManaged.contains(id) {
            autoFailed.insert(id)
            autoManaged.remove(id)
        } else {
            banner = "Falha ao baixar “\(tracks[id]?.title ?? "faixa")” para o offline."
        }
        if downloadingIds.isEmpty { syncAutoOffline() }
    }

    func removeOffline(_ id: String) {
        if let f = offlineFiles[id] {
            try? FileManager.default.removeItem(at: DownloadService.offlineDir.appendingPathComponent(f))
        }
        offlineFiles.removeValue(forKey: id)
        offlineIds.remove(id)
    }

    func removeAllOffline() {
        DownloadService.shared.cancelAll()
        for id in Array(offlineFiles.keys) { removeOffline(id) }
        downloadingIds.removeAll()
        downloadProgress.removeAll()
    }

    var offlineBytes: Int64 {
        offlineFiles.values.reduce(0) { sum, f in
            let p = DownloadService.offlineDir.appendingPathComponent(f).path
            let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? NSNumber)?.int64Value ?? 0
            return sum + size
        }
    }

    // MARK: - Cache e índices

    private var cacheURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("library.json")
    }

    private func loadCache() {
        guard let data = try? Data(contentsOf: cacheURL),
              let cache = try? JSONDecoder().decode(LibraryCache.self, from: data),
              cache.version == libraryCacheVersion else { return }   // cache antigo: baixa tudo de novo
        var map: [String: Track] = [:]
        for t in cache.tracks { map[t.id] = t }
        tracks = map
        cursor = cache.cursor
        rebuildIndexes()
    }

    private func saveCache() {
        let cache = LibraryCache(cursor: cursor, tracks: Array(tracks.values), version: libraryCacheVersion)
        let url = cacheURL
        Task.detached(priority: .utility) {
            if let data = try? JSONEncoder().encode(cache) { try? data.write(to: url, options: .atomic) }
        }
    }

    private func rebuildIndexes() {
        let all = Array(tracks.values)
        sortedTrackIds = all
            .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
            .map { $0.id }

        var albumMap: [String: AlbumGroup] = [:]
        var artistMap: [String: ArtistGroup] = [:]
        for t in all {
            let albumKey = t.albumId.isEmpty ? "album:\(t.album)|\(t.albumArtist)" : t.albumId
            if var a = albumMap[albumKey] {
                a.trackIds.append(t.id)
                albumMap[albumKey] = a
            } else {
                albumMap[albumKey] = AlbumGroup(id: albumKey, name: t.album.isEmpty ? "Sem álbum" : t.album,
                                                artist: t.albumArtist.isEmpty ? t.artist : t.albumArtist,
                                                year: t.year, trackIds: [t.id])
            }
            let artistName = t.albumArtist.isEmpty ? t.artist : t.albumArtist
            let artistKey = t.artistId.isEmpty ? "artist:\(artistName)" : t.artistId
            if var a = artistMap[artistKey] {
                a.trackIds.append(t.id)
                artistMap[artistKey] = a
            } else {
                artistMap[artistKey] = ArtistGroup(id: artistKey, name: artistName.isEmpty ? "Desconhecido" : artistName, trackIds: [t.id])
            }
        }
        recentlyAddedIds = all.sorted { $0.added > $1.added }.prefix(20).map { $0.id }
        var keys: [String: String] = [:]
        var files: [String: String] = [:]
        for t in all {
            keys[Self.matchKey(title: t.title, artist: t.artist)] = t.id
            let name = (t.file as NSString).lastPathComponent
            if !name.isEmpty { files[name] = t.id }
        }
        keyIndex = keys
        fileIndex = files
        albums = albumMap.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        artists = artistMap.values.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

// MARK: - Cache de imagens (com cabeçalho de autorização)

final class ImageLoader {
    static let shared = ImageLoader()
    private let cache = NSCache<NSString, UIImage>()

    func load(_ url: URL, headers: [String: String] = [:]) async -> UIImage? {
        let key = url.absoluteString as NSString
        if let hit = cache.object(forKey: key) { return hit }
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) ?? false,
              let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }
}
