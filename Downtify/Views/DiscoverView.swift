import SwiftUI

/// Estado da aba Descobrir (fica na memória enquanto o app está aberto).
@MainActor
final class DiscoverStore: ObservableObject {
    @Published var feed = DiscoverFeed()
    @Published var loading = false
    @Published var error: String?
    private var loadedAt: Date?

    func load(app: AppState, force: Bool = false) async {
        guard let client = app.client, !loading else { return }
        if !force, let t = loadedAt, Date().timeIntervalSince(t) < 900, !feed.artists.isEmpty { return }
        guard !app.artists.isEmpty else { return }
        loading = true
        error = nil
        defer { loading = false }
        let lib = app.libraryArtistsPayload()
        let names = app.playlists.map { $0.name }
        let artistsTask = Task { try await client.discoverArtists(library: lib) }
        let collTask = Task { try await client.discoverCollections(library: lib, playlistNames: names) }
        var next = DiscoverFeed()
        var failure: Error?
        do {
            let r = try await artistsTask.value
            next.artists = r.artists
            next.seeds = r.seeds
        } catch { failure = error }
        do {
            let c = try await collTask.value
            next.albums = c.albums
            next.moreAlbums = c.more
            next.playlists = c.playlists
        } catch { failure = failure ?? error }
        if next.artists.isEmpty && next.albums.isEmpty && next.playlists.isEmpty, let failure {
            error = failure.localizedDescription
        } else {
            feed = next
            loadedAt = Date()
        }
    }
}

struct DiscoverView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    @StateObject private var store = DiscoverStore()

    private var lastPlayed: Track? { app.recentlyPlayed.compactMap { app.tracks[$0] }.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    radioCards

                    if store.loading && store.feed.artists.isEmpty {
                        HStack(spacing: 10) { ProgressView(); Text("Procurando novidades para você…").font(.footnote).foregroundStyle(.secondary) }
                            .padding(.horizontal)
                    }
                    if let e = store.error {
                        Text(e).font(.footnote).foregroundStyle(.red).padding(.horizontal)
                    }
                    if app.artists.isEmpty {
                        Text("Assim que sua biblioteca tiver músicas, as sugestões aparecem aqui.")
                            .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
                    }

                    if !store.feed.artists.isEmpty { artistsShelf }
                    if !store.feed.albums.isEmpty { albumsShelf(title: "Álbuns para você", albums: store.feed.albums) }
                    if !store.feed.playlists.isEmpty { playlistsShelf }
                    if !store.feed.moreAlbums.isEmpty { albumsShelf(title: "Mais dos seus artistas", albums: store.feed.moreAlbums) }

                    VStack(spacing: 10) {
                        NavigationLink { ChartsView() } label: { linkRow("Paradas de sucesso", "chart.line.uptrend.xyaxis") }
                        NavigationLink { MonitorView() } label: { linkRow("Monitor de playlists e artistas", "bell.badge.fill") }
                        NavigationLink { PodcastsView() } label: { linkRow("Podcasts", "mic.fill") }
                        NavigationLink { OfflineContent() } label: { linkRow("Offline", "arrow.down.circle.fill") }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                }
                .padding(.vertical)
            }
            .navigationTitle("Descobrir")
            .refreshable { await store.load(app: app, force: true) }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { Task { await store.load(app: app, force: true) } } label: { Image(systemName: "arrow.clockwise") }
                        .disabled(store.loading)
                }
            }
            .task { await store.load(app: app) }
            .miniPlayerInset()
        }
    }

    private func linkRow(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Theme.accent).frame(width: 28)
            Text(title)
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
        }
        .padding(14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }

    // MARK: Rádio (músicas parecidas)

    @ViewBuilder private var radioCards: some View {
        if let t = lastPlayed {
            VStack(alignment: .leading, spacing: 10) {
                Text("Músicas parecidas").font(.title3.bold()).padding(.horizontal)
                NavigationLink { SimilarTracksView(artist: t.artist, title: t.title) } label: {
                    HStack(spacing: 12) {
                        CoverView(trackId: t.hasCover ? t.id : nil, size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Parecidas com “\(t.title)”").font(.subheadline.weight(.semibold)).lineLimit(2)
                            Text("Rádio de \(t.artist)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .padding(.horizontal)
            }
        }
    }

    // MARK: Prateleiras

    private var artistsShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Artistas que você pode gostar").font(.title3.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 16) {
                    ForEach(store.feed.artists) { a in
                        NavigationLink {
                            SongListScreen(title: a.name, subtitle: a.because.isEmpty ? nil : "Porque você ouve \(a.because.prefix(2).joined(separator: " e "))",
                                           coverURL: a.pictureURL, kindLabel: "Artista", batchKind: "playlist", sourceURL: "", followArtist: a.name) {
                                try await app.client?.search(query: a.name) ?? []
                            }
                        } label: {
                            VStack(spacing: 6) {
                                CoverView(trackId: nil, size: 110, remote: a.pictureURL).clipShape(Circle())
                                Text(a.name).font(.footnote.weight(.medium)).lineLimit(1)
                                if let b = a.because.first { Text("como \(b)").font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
                            }
                            .frame(width: 110)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func albumsShelf(title: String, albums: [DiscoverAlbum]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(albums) { al in
                        NavigationLink {
                            ResolvedListView(title: al.name, subtitle: al.artist, coverURL: al.coverURL, kindLabel: "Álbum",
                                             batchKind: "album", url: al.url, fallbackQuery: "\(al.artist) \(al.name)")
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverView(trackId: nil, size: 130, remote: al.coverURL)
                                Text(al.name).font(.footnote.weight(.medium)).lineLimit(1)
                                Text(al.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 130, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private var playlistsShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Playlists sugeridas").font(.title3.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(store.feed.playlists) { p in
                        NavigationLink {
                            ResolvedListView(title: p.name, subtitle: p.owner, coverURL: p.coverURL, kindLabel: "Playlist",
                                             batchKind: "playlist", url: p.url, fallbackQuery: p.artist.isEmpty ? p.name : p.artist)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CoverView(trackId: nil, size: 130, remote: p.coverURL)
                                Text(p.name).font(.footnote.weight(.medium)).lineLimit(1)
                                Text(p.owner).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            .frame(width: 130, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

// MARK: - Lista de músicas do catálogo (ainda não baixadas)

/// Mostra músicas do catálogo com prévia (play) e botão de baixar, mais "Tocar prévias" e "Baixar tudo".
struct SongListScreen: View {
    @EnvironmentObject var app: AppState
    let title: String
    var subtitle: String? = nil
    var coverURL: URL? = nil
    var kindLabel: String = ""
    var batchKind: String = "playlist"
    var sourceURL: String = ""
    var note: String? = nil
    var followArtist: String? = nil
    let loader: () async throws -> [SongInfo]

    @State private var songs: [SongInfo] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var tint: Color = Color(white: 0.25)

    private var cover: CGFloat { min(UIScreen.main.bounds.width * 0.5, 240) }

    var body: some View {
        List {
            VStack(spacing: 14) {
                CoverView(trackId: nil, size: cover, remote: coverURL)
                    .shadow(color: .black.opacity(0.4), radius: 20, y: 8)
                VStack(spacing: 4) {
                    if !kindLabel.isEmpty { Text(kindLabel.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).tracking(1) }
                    Text(title).font(.title2.bold()).multilineTextAlignment(.center).lineLimit(3)
                    if let subtitle, !subtitle.isEmpty { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                    if let note { Text(note).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }
                HStack(spacing: 10) {
                    Button { app.playPreview(songs[0], queue: songs) } label: { Label("Ouvir prévia", systemImage: "play.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                    Button {
                        let r = ResolvedURL(kind: batchKind, name: title, subtitle: subtitle ?? "", coverURL: coverURL?.absoluteString, tracks: songs)
                        Task { await app.requestBatch(r, sourceURL: sourceURL) }
                    } label: { Label("Baixar tudo", systemImage: "arrow.down.circle").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
                .disabled(songs.isEmpty)
                .padding(.horizontal)
            }
            .frame(maxWidth: .infinity)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .padding(.vertical, 8)

            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }.listRowBackground(Color.clear)
            }
            if let errorText {
                Text(errorText).font(.footnote).foregroundStyle(.red).listRowBackground(Color.clear)
            }
            if !loading && errorText == nil && songs.isEmpty {
                Text("Nada encontrado.").foregroundStyle(.secondary).listRowBackground(Color.clear)
            }
            ForEach(songs) { s in
                SongResultRow(song: s, songs: songs).listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(TintBackground(tint: tint))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let name = followArtist {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { Task { await app.followArtist(name) } } label: { Label("Seguir", systemImage: "bell.badge") }
                }
            }
        }
        .task {
            await load()
            if let url = coverURL, let img = await ImageLoader.shared.load(url), let c = img.dominantColor() { tint = c }
        }
        .miniPlayerInset()
    }

    private func load() async {
        loading = true
        errorText = nil
        do { songs = try await loader() } catch { errorText = friendlyError(error.localizedDescription) }
        loading = false
    }
}

/// Abre um álbum/playlist sugerido: tenta resolver o link no servidor; se não der, busca pelo nome.
struct ResolvedListView: View {
    @EnvironmentObject var app: AppState
    let title: String
    var subtitle: String
    var coverURL: URL?
    var kindLabel: String
    var batchKind: String
    var url: String?
    var fallbackQuery: String

    var body: some View {
        SongListScreen(title: title, subtitle: subtitle, coverURL: coverURL, kindLabel: kindLabel,
                       batchKind: batchKind, sourceURL: url ?? "") {
            if let client = app.client {
                if let url, let r = try? await client.resolve(url: url), !r.tracks.isEmpty { return r.tracks }
                return try await client.search(query: fallbackQuery)
            }
            return []
        }
    }
}

/// Músicas parecidas com uma faixa (rádio do YouTube Music via servidor).
struct SimilarTracksView: View {
    @EnvironmentObject var app: AppState
    let artist: String
    let title: String?

    var body: some View {
        SongListScreen(title: title.map { "Parecidas com “\($0)”" } ?? "Parecidas com \(artist)",
                       subtitle: artist, kindLabel: "Rádio", batchKind: "playlist") {
            try await app.client?.similarTracks(artist: artist, title: title, limit: 40) ?? []
        }
    }
}
