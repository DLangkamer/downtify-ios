import SwiftUI

/// Paradas de sucesso (Deezer): músicas, álbuns, artistas e playlists mais ouvidos do mundo.
struct ChartsView: View {
    @EnvironmentObject var app: AppState
    enum Page: String, CaseIterable { case songs = "Músicas", albums = "Álbuns", artists = "Artistas", playlists = "Playlists" }

    @State private var page = Page.songs
    @State private var feed = ChartFeed()
    @State private var loading = true
    @State private var errorText: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Parada", selection: $page) {
                ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 8)

            List {
                if loading { HStack { Spacer(); ProgressView(); Spacer() } }
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
                switch page {
                case .songs:
                    if !feed.songs.isEmpty {
                        Button { app.playPreview(feed.songs[0], queue: feed.songs) } label: {
                            Label("Ouvir prévias do topo", systemImage: "play.fill")
                        }
                    }
                    ForEach(Array(feed.songs.enumerated()), id: \.offset) { i, s in
                        HStack(spacing: 10) {
                            Text("\(i + 1)").font(.footnote.monospacedDigit()).foregroundStyle(.secondary).frame(width: 26)
                            SongResultRow(song: s, songs: feed.songs)
                        }
                    }
                case .albums:
                    ForEach(feed.albums) { al in
                        NavigationLink {
                            ResolvedListView(title: al.name, subtitle: al.artist, coverURL: al.coverURL, kindLabel: "Álbum",
                                             batchKind: "album", url: al.url, fallbackQuery: "\(al.artist) \(al.name)")
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(trackId: nil, size: 52, remote: al.coverURL)
                                VStack(alignment: .leading) { Text(al.name).lineLimit(1); Text(al.artist).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                case .artists:
                    ForEach(feed.artists) { a in
                        NavigationLink {
                            SongListScreen(title: a.name, coverURL: a.pictureURL, kindLabel: "Artista", followArtist: a.name) {
                                try await app.client?.search(query: a.name) ?? []
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(trackId: nil, size: 52, remote: a.pictureURL).clipShape(Circle())
                                Text(a.name).lineLimit(1)
                            }
                        }
                    }
                case .playlists:
                    ForEach(feed.playlists) { p in
                        NavigationLink {
                            ResolvedListView(title: p.name, subtitle: p.owner, coverURL: p.coverURL, kindLabel: "Playlist",
                                             batchKind: "playlist", url: p.url, fallbackQuery: p.name)
                        } label: {
                            HStack(spacing: 12) {
                                CoverView(trackId: nil, size: 52, remote: p.coverURL)
                                VStack(alignment: .leading) { Text(p.name).lineLimit(1); Text(p.owner).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
            .listStyle(.plain)
        }
        .navigationTitle("Paradas de sucesso")
        .refreshable { await load() }
        .task { await load() }
        .miniPlayerInset()
    }

    private func load() async {
        guard let client = app.client else { return }
        do { feed = try await client.chart(limit: 30); errorText = nil }
        catch { errorText = error.localizedDescription }
        loading = false
    }
}
