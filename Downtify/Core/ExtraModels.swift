import Foundation

// MARK: - Descobrir

struct DiscoverArtist: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let pictureURL: URL?
    let fans: Int
    let because: [String]
}

struct DiscoverAlbum: Identifiable, Hashable {
    var id: String { key.isEmpty ? "\(artist)|\(name)" : key }
    let key: String
    let name: String
    let artist: String
    let year: String
    let coverURL: URL?
    let url: String?
    let because: [String]
    let reason: String
}

struct DiscoverPlaylist: Identifiable, Hashable {
    var id: String { url ?? name }
    let name: String
    let owner: String
    let coverURL: URL?
    let url: String?
    let artist: String
    let reason: String
}

struct DiscoverFeed {
    var artists: [DiscoverArtist] = []
    var albums: [DiscoverAlbum] = []
    var moreAlbums: [DiscoverAlbum] = []
    var playlists: [DiscoverPlaylist] = []
    var seeds: [String] = []
}

// MARK: - Podcasts

struct PodcastShow: Identifiable, Hashable {
    let id: Int
    let name: String
    let author: String
    let description: String
    let artworkURL: URL?
    let episodeCount: Int
    let downloadedCount: Int
}

struct PodcastEpisode: Identifiable, Hashable {
    let id: Int
    let showId: Int
    let title: String
    let description: String
    let publishedAt: Date?
    let duration: Double
    let filename: String?
    var position: Double
    var played: Bool
    var downloaded: Bool { filename != nil }
}

struct PodcastSearchResult: Identifiable, Hashable {
    var id: String { feedURL }
    let name: String
    let author: String
    let feedURL: String
    let artworkURL: URL?
}

struct BuyLink: Identifiable, Hashable {
    var id: String { store + url }
    let store: String
    let label: String
    let url: String
    let match: Bool
    let price: Double?
    let currency: String
}

// MARK: - Monitor (acompanhar playlists e artistas)

struct Watch: Identifiable, Hashable {
    let id: Int
    let name: String
    let kind: String            // playlist | artist | podcast
    let url: String
    let source: String
    var intervalMinutes: Int
    var enabled: Bool
    let lastChecked: Date?
    let trackCount: Int
    let releaseTypes: [String]
    let newOnly: Bool

    var isArtist: Bool { kind == "artist" }
}

struct WatchTrack: Identifiable, Hashable {
    let id: String
    let title: String
    let artist: String
    let outcome: String
}

struct WatchFailure: Identifiable, Hashable {
    var id: String { name + error }
    let name: String
    let artist: String
    let error: String
    let attempts: Int
}

struct WatchDetail {
    var tracks: [WatchTrack] = []
    var failures: [WatchFailure] = []
    var missing = 0
}

// MARK: - Paradas de sucesso

struct ChartFeed {
    var songs: [SongInfo] = []
    var albums: [DiscoverAlbum] = []
    var artists: [DiscoverArtist] = []
    var playlists: [DiscoverPlaylist] = []
}

// MARK: - Lançamentos que faltam (Wanted)

struct WantedRelease: Identifiable, Hashable {
    let id: String
    let name: String
    let year: String
    let state: String          // partly | missing
    let have: Int
    let total: Int
    let checked: Bool
    let coverURL: URL?
}

struct WantedArtist: Identifiable, Hashable {
    var id: Int { watchId }
    let watchId: Int
    let name: String
    let releases: [WantedRelease]
    let missingTracks: Int
    let unchecked: Int
    let checking: Bool
}

struct WantedJob: Hashable {
    let kind: String           // check | download
    let running: Bool
    let stopping: Bool
    let done: Int
    let total: Int
    let current: String
}

struct WantedFeed {
    var artists: [WantedArtist] = []
    var totalTracks = 0
    var totalReleases = 0
    var job: WantedJob?
}
