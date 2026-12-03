import Foundation

// MARK: - JSON genérico (usado para guardar o objeto "song" do servidor sem perder campos)

enum JSONValue: Codable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "JSON inválido") }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .array(let a): try c.encode(a)
        case .object(let o): try c.encode(o)
        case .null: try c.encodeNil()
        }
    }

    subscript(key: String) -> JSONValue? {
        if case .object(let o) = self { return o[key] }
        return nil
    }

    var stringValue: String? {
        switch self {
        case .string(let s): return s.isEmpty ? nil : s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        default: return nil
        }
    }
    var doubleValue: Double? {
        switch self {
        case .number(let n): return n
        case .string(let s): return Double(s)
        default: return nil
        }
    }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var arrayValue: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
}

extension KeyedDecodingContainer {
    /// Lê String ou número como String; devolve nil se ausente ou de outro tipo.
    func lenientString(_ key: Key) -> String? {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return String(Int(d)) }
        return nil
    }
    func lenientInt(_ key: Key) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int(d) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Int(s) }
        return nil
    }
    func lenientDouble(_ key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Double(s) }
        return nil
    }
    func lenientBool(_ key: Key) -> Bool? {
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b }
        return nil
    }
}

// MARK: - Servidor e autenticação

struct ServerCapabilities: Decodable {
    var passwordSignIn = true
    var pairing = true
    var transcodingAvailable = false
    var transcodingFormats: [String] = []
    var lyrics = false
    var playlistEditing = false
    var playlistDelete = false

    private enum Keys: String, CodingKey {
        case passwordSignIn = "password_sign_in"
        case pairing, transcoding, lyrics
        case playlistEditing = "playlist_editing"
        case playlistDelete = "playlist_delete"
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        passwordSignIn = c.lenientBool(.passwordSignIn) ?? true
        pairing = c.lenientBool(.pairing) ?? true
        lyrics = c.lenientBool(.lyrics) ?? false
        playlistEditing = c.lenientBool(.playlistEditing) ?? false
        playlistDelete = c.lenientBool(.playlistDelete) ?? false
        if let t = try? c.decode(JSONValue.self, forKey: .transcoding) {
            transcodingAvailable = t["available"]?.boolValue ?? false
            transcodingFormats = t["formats"]?.arrayValue?.compactMap { $0.stringValue } ?? []
        }
    }
}

struct ServerInfo: Decodable {
    var serverId: String
    var name: String
    var product: String
    var version: String
    var apiVersion: Int
    var requireSignIn: Bool
    var capabilities: ServerCapabilities

    private enum Keys: String, CodingKey {
        case serverId = "server_id", name, product, version
        case apiVersion = "api_version", requireSignIn = "require_sign_in", capabilities
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        serverId = c.lenientString(.serverId) ?? ""
        name = c.lenientString(.name) ?? "Downtify"
        product = c.lenientString(.product) ?? ""
        version = c.lenientString(.version) ?? ""
        apiVersion = c.lenientInt(.apiVersion) ?? 1
        requireSignIn = c.lenientBool(.requireSignIn) ?? true
        capabilities = (try? c.decode(ServerCapabilities.self, forKey: .capabilities)) ?? ServerCapabilities()
    }
}

struct AuthResponse: Decodable {
    struct User: Decodable { var username: String?; var role: String? }
    var token: String
    var user: User?
}

// MARK: - Biblioteca

struct Track: Codable, Identifiable, Hashable {
    let id: String
    var file: String
    var title: String
    var artist: String
    var album: String
    var albumArtist: String
    var albumId: String
    var artistId: String
    var trackNumber: Int
    var year: String
    var duration: Double
    var codec: String
    var bitrate: Int
    var size: Int
    var hasCover: Bool
    var explicit: Bool
    var added: Int
    var revision: String?

    enum CodingKeys: String, CodingKey {
        case id, file, title, artist, album
        case albumArtist = "album_artist"
        case albumId = "album_id"
        case artistId = "artist_id"
        case trackNumber = "track_number"
        case year, duration, codec, bitrate, size
        case hasCover = "has_cover"
        case explicit, added, revision
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenientString(.id) ?? UUID().uuidString
        file = c.lenientString(.file) ?? ""
        title = c.lenientString(.title) ?? (file as NSString).lastPathComponent
        artist = c.lenientString(.artist) ?? ""
        album = c.lenientString(.album) ?? ""
        albumArtist = c.lenientString(.albumArtist) ?? ""
        albumId = c.lenientString(.albumId) ?? ""
        artistId = c.lenientString(.artistId) ?? ""
        trackNumber = c.lenientInt(.trackNumber) ?? 0
        year = c.lenientString(.year) ?? ""
        duration = c.lenientDouble(.duration) ?? 0
        codec = c.lenientString(.codec) ?? ""
        bitrate = c.lenientInt(.bitrate) ?? 0
        size = c.lenientInt(.size) ?? 0
        hasCover = c.lenientBool(.hasCover) ?? false
        explicit = c.lenientBool(.explicit) ?? false
        added = c.lenientInt(.added) ?? 0
        revision = c.lenientString(.revision)
    }

    /// Faixa "de passagem" (prévia da busca/similares ou episódio de podcast): não existe na biblioteca.
    /// `file` guarda o video_id (prévia) ou o caminho do arquivo no servidor (podcast).
    static func transient(id: String, file: String, title: String, artist: String, album: String = "", duration: Double = 0) -> Track {
        let obj: [String: Any] = ["id": id, "file": file, "title": title, "artist": artist, "album": album, "duration": duration, "has_cover": false]
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return (try? JSONDecoder().decode(Track.self, from: data)) ?? (try! JSONDecoder().decode(Track.self, from: Data("{}".utf8)))
    }

    var isTransient: Bool { id.hasPrefix("preview:") || id.hasPrefix("podcast:") }
}

struct LibraryResponse: Decodable {
    var cursor: Int
    var full: Bool
    var tracks: [Track]
    var deleted: [String]

    private enum Keys: String, CodingKey { case cursor, full, tracks, deleted }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        cursor = c.lenientInt(.cursor) ?? 0
        full = c.lenientBool(.full) ?? false
        tracks = (try? c.decode([Track].self, forKey: .tracks)) ?? []
        if let ids = try? c.decode([JSONValue].self, forKey: .deleted) {
            deleted = ids.compactMap { $0.stringValue }
        } else {
            deleted = []
        }
    }
}

struct PlaylistDTO: Decodable, Identifiable, Hashable {
    var id: String { name }
    var name: String
    var liked: Bool
    var manual: Bool
    var count: Int
    var trackIds: [String]
    var owner: String?
    var mine: Bool

    private enum Keys: String, CodingKey {
        case name, liked, manual, count, owner, mine
        case trackIds = "track_ids"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = c.lenientString(.name) ?? "Playlist"
        liked = c.lenientBool(.liked) ?? false
        manual = c.lenientBool(.manual) ?? false
        trackIds = ((try? c.decode([JSONValue].self, forKey: .trackIds)) ?? []).compactMap { $0.stringValue }
        count = c.lenientInt(.count) ?? trackIds.count
        owner = c.lenientString(.owner)
        mine = c.lenientBool(.mine) ?? true
    }
}

// MARK: - Busca / pedidos de download

/// Faixa vinda da busca do servidor. Guarda o JSON original para devolvê-lo intacto no pedido de download.
struct SongInfo: Hashable, Identifiable {
    var raw: JSONValue

    var id: String {
        raw["song_id"]?.stringValue ?? raw["url"]?.stringValue ?? "\(title)-\(artist)"
    }
    var title: String { raw["name"]?.stringValue ?? raw["title"]?.stringValue ?? "Sem título" }
    var artist: String {
        if let a = raw["artist"]?.stringValue { return a }
        if let arr = raw["artists"]?.arrayValue { return arr.compactMap { $0.stringValue }.joined(separator: ", ") }
        return ""
    }
    var album: String { raw["album_name"]?.stringValue ?? "" }
    var url: String? { raw["url"]?.stringValue }
    var coverURL: URL? { raw["cover_url"]?.stringValue.flatMap { URL(string: $0) } }
    var duration: Double? { raw["duration"]?.doubleValue }
    var source: String? { raw["source"]?.stringValue }
}

struct ResolvedURL {
    var kind: String
    var name: String
    var subtitle: String
    var coverURL: String?
    var tracks: [SongInfo]
}

struct QueueJob: Decodable, Identifiable, Hashable {
    var id: String
    var song: SongInfo
    var status: String
    var progress: Double
    var message: String
    var filename: String?
    var provider: String?
    var position: Int?

    private enum Keys: String, CodingKey { case song, status, progress, message, filename, provider, position }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let raw = (try? c.decode(JSONValue.self, forKey: .song)) ?? .null
        song = SongInfo(raw: raw)
        id = song.id
        status = c.lenientString(.status) ?? "queued"
        progress = c.lenientDouble(.progress) ?? 0
        message = c.lenientString(.message) ?? ""
        filename = c.lenientString(.filename)
        provider = c.lenientString(.provider)
        position = c.lenientInt(.position)
    }
}

// MARK: - Qualidade

struct TranscodeOption: Equatable {
    var format: String
    var bitrate: Int
}

enum CellularQuality: String, CaseIterable, Identifiable {
    case original, mp3_192, aac_192, mp3_128

    var id: String { rawValue }

    var label: String {
        switch self {
        case .original: return "Original"
        case .mp3_192: return "MP3 192 kbps"
        case .aac_192: return "AAC 192 kbps"
        case .mp3_128: return "MP3 128 kbps"
        }
    }

    var option: TranscodeOption? {
        switch self {
        case .original: return nil
        case .mp3_192: return TranscodeOption(format: "mp3", bitrate: 192)
        case .aac_192: return TranscodeOption(format: "aac", bitrate: 192)
        case .mp3_128: return TranscodeOption(format: "mp3", bitrate: 128)
        }
    }
}

/// Formatos que o AVPlayer do iOS não toca: precisam ser transcodificados pelo servidor.
func trackNeedsTranscode(_ t: Track) -> Bool {
    let codec = t.codec.lowercased()
    let ext = (t.file as NSString).pathExtension.lowercased()
    return ["opus", "vorbis", "ogg", "webm"].contains(where: { codec.contains($0) }) || ["opus", "ogg", "oga", "webm"].contains(ext)
}

// MARK: - Letras (LRC)

struct LyricLine: Identifiable, Hashable {
    let id: Int
    let time: Double
    let text: String
}

struct TrackLyrics {
    var synced: [LyricLine]
    var plain: String?
    var isEmpty: Bool { synced.isEmpty && (plain ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

enum LRC {
    /// Converte texto LRC ("[01:23.45] letra") em linhas ordenadas por tempo. Ignora tags como [ar:...].
    static func parse(_ text: String) -> [LyricLine] {
        guard let regex = try? NSRegularExpression(pattern: "\\[(\\d{1,3}):(\\d{2})(?:[.:](\\d{1,3}))?\\]") else { return [] }
        var raw: [(Double, String)] = []
        for line in text.components(separatedBy: .newlines) {
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let content = ns.substring(from: last.range.location + last.range.length).trimmingCharacters(in: .whitespaces)
            for m in matches {
                let mm = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let ss = Double(ns.substring(with: m.range(at: 2))) ?? 0
                var frac = 0.0
                if m.range(at: 3).location != NSNotFound {
                    let f = ns.substring(with: m.range(at: 3))
                    frac = (Double(f) ?? 0) / pow(10, Double(f.count))
                }
                raw.append((mm * 60 + ss + frac, content))
            }
        }
        raw.sort { $0.0 < $1.0 }
        return raw.enumerated().map { LyricLine(id: $0.offset, time: $0.element.0, text: $0.element.1) }
    }
}
