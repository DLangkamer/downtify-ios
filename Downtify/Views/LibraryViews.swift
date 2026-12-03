import SwiftUI

struct LibraryView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager

    enum Mode: String, CaseIterable { case songs = "Músicas", albums = "Álbuns", artists = "Artistas", playlists = "Playlists" }

    @State private var mode = Mode.songs
    @State private var query = ""
    @State private var creatingPlaylist = false
    enum SortMode: String, CaseIterable, Identifiable {
        case title = "Título", artist = "Artista", recent = "Adicionadas recentemente", played = "Mais tocadas", year = "Ano"
        var id: String { rawValue }
    }
    @State private var sortMode = SortMode.title
    @State private var decade: Int?
    @State private var newPlaylistName = ""

    private func decadeOf(_ t: Track) -> Int? {
        guard let y = Int(t.year.prefix(4)), y > 1900 else { return nil }
        return y / 10 * 10
    }

    private var decades: [Int] {
        Array(Set(app.tracks.values.compactMap(decadeOf))).sorted(by: >)
    }

    private var filteredIds: [String] {
        let q = query.trimmingCharacters(in: .whitespaces)
        var ids = app.sortedTrackIds
        if let decade { ids = ids.filter { app.tracks[$0].flatMap(decadeOf) == decade } }
        if !q.isEmpty {
            ids = ids.filter { id in
                guard let t = app.tracks[id] else { return false }
                return t.title.localizedCaseInsensitiveContains(q) || t.artist.localizedCaseInsensitiveContains(q)
                    || t.album.localizedCaseInsensitiveContains(q)
            }
        }
        switch sortMode {
        case .title: return ids
        case .artist: return ids.sorted { (app.tracks[$0]?.artist ?? "").localizedCaseInsensitiveCompare(app.tracks[$1]?.artist ?? "") == .orderedAscending }
        case .recent: return ids.sorted { (app.tracks[$0]?.added ?? 0) > (app.tracks[$1]?.added ?? 0) }
        case .played: return ids.sorted { (app.playStats[$0]?.count ?? 0) > (app.playStats[$1]?.count ?? 0) }
        case .year: return ids.sorted { (app.tracks[$0]?.year ?? "") > (app.tracks[$1]?.year ?? "") }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Modo", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)

                if app.tracks.isEmpty && mode != .playlists {
                    emptyState
                } else {
                    switch mode {
                    case .songs: songsList
                    case .albums: albumsList
                    case .artists: artistsList
                    case .playlists: playlistsList
                    }
                }
            }
            .navigationTitle("Biblioteca")
            .searchable(text: $query, prompt: "Buscar na biblioteca")
            .alert("Nova playlist", isPresented: $creatingPlaylist) {
                TextField("Nome", text: $newPlaylistName)
                Button("Cancelar", role: .cancel) { newPlaylistName = "" }
                Button("Criar") {
                    let n = newPlaylistName
                    newPlaylistName = ""
                    Task { await app.createPlaylist(name: n) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if mode == .playlists && app.canEditPlaylists {
                        Button { creatingPlaylist = true } label: { Image(systemName: "plus") }
                            .accessibilityLabel("Nova playlist")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if mode == .songs {
                        Menu {
                            Picker("Ordenar", selection: $sortMode) { ForEach(SortMode.allCases) { Text($0.rawValue).tag($0) } }
                            Picker("Década", selection: $decade) {
                                Text("Todas").tag(Int?.none)
                                ForEach(decades, id: \.self) { Text("\($0)s").tag(Int?.some($0)) }
                            }
                        } label: {
                            Image(systemName: decade == nil && sortMode == .title ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if app.isSyncing { ProgressView() }
                }
            }
            .navigationDestination(for: AlbumGroup.self) { album in
                TrackCollectionView(title: album.name, subtitle: album.artist, kind: "Álbum",
                                    ids: album.trackIds.sorted { (app.tracks[$0]?.trackNumber ?? 0) < (app.tracks[$1]?.trackNumber ?? 0) })
            }
            .navigationDestination(for: PlaylistDTO.self) { p in
                PlaylistDetailView(name: p.name)
            }
            .navigationDestination(for: ArtistGroup.self) { artist in
                TrackCollectionView(title: artist.name, kind: "Artista", ids: artist.trackIds.sorted {
                    (app.tracks[$0]?.album ?? "", app.tracks[$0]?.trackNumber ?? 0) < (app.tracks[$1]?.album ?? "", app.tracks[$1]?.trackNumber ?? 0)
                })
            }
            .miniPlayerInset()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            if app.isSyncing {
                ProgressView("Sincronizando biblioteca…")
            } else {
                Image(systemName: "music.note").font(.largeTitle).foregroundStyle(.secondary)
                Text("Biblioteca vazia").font(.headline)
                Text("Peça músicas na aba Buscar ou puxe para atualizar.").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .refreshable { await app.syncLibrary(force: true) }
    }

    private var songsList: some View {
        let ids = filteredIds
        return List {
            ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                if let t = app.tracks[id] {
                    Button {
                        player.play(ids.compactMap { app.tracks[$0] }, startAt: i)
                    } label: { TrackRow(track: t) }
                    .buttonStyle(.plain)
                }
            }
        }
        .listStyle(.plain)
        .refreshable { await app.syncAll() }
    }

    private var albumsList: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let list = q.isEmpty ? app.albums : app.albums.filter {
            $0.name.localizedCaseInsensitiveContains(q) || $0.artist.localizedCaseInsensitiveContains(q)
        }
        return List(list) { album in
            NavigationLink(value: album) {
                HStack(spacing: 12) {
                    CoverView(trackId: coverTrack(album.trackIds), size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(album.name).lineLimit(1)
                        Text([album.artist, album.year].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable { await app.syncAll() }
    }

    private var artistsList: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let list = q.isEmpty ? app.artists : app.artists.filter { $0.name.localizedCaseInsensitiveContains(q) }
        return List(list) { artist in
            NavigationLink(value: artist) {
                HStack(spacing: 12) {
                    CoverView(trackId: coverTrack(artist.trackIds), size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artist.name).lineLimit(1)
                        Text("\(artist.trackIds.count) faixas").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.plain)
        .refreshable { await app.syncAll() }
    }

    private var playlistsList: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let list = app.playlists.filter { !$0.liked && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q)) }
        return List {
            if !app.likedIds.isEmpty && q.isEmpty {
                NavigationLink {
                    TrackCollectionView(title: "Curtidas", kind: "Playlist", ids: app.likedIds)
                } label: {
                    Label("Curtidas (\(app.likedIds.count))", systemImage: "heart.fill")
                }
            }
            ForEach(list.filter { $0.mine || $0.owner == nil }) { p in playlistRow(p) }
            let others = list.filter { !($0.mine || $0.owner == nil) }
            if !others.isEmpty {
                Section("De outras pessoas") {
                    ForEach(others) { p in playlistRow(p) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if list.isEmpty && app.likedIds.isEmpty {
                Text("Nenhuma playlist ainda.").foregroundStyle(.secondary)
            }
        }
        .refreshable { await app.syncAll() }
    }

    private func playlistRow(_ p: PlaylistDTO) -> some View {
        NavigationLink(value: p) {
            HStack(spacing: 12) {
                CoverView(trackId: coverTrack(p.trackIds), size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).lineLimit(1)
                    Text("\(p.count) faixas" + ((p.mine || p.owner == nil) ? "" : " · de \(p.owner ?? "")"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func coverTrack(_ ids: [String]) -> String? {
        ids.first(where: { app.tracks[$0]?.hasCover == true })
    }
}

struct OfflineView: View {
    var body: some View { NavigationStack { OfflineContent() } }
}

struct OfflineContent: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        let ids = app.sortedTrackIds.filter { app.offlineIds.contains($0) }
        Group {
            if ids.isEmpty && app.downloadingIds.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Nada baixado ainda").font(.headline)
                    Text("Segure uma faixa e escolha “Baixar para offline”, ou use o botão ⬇︎ em álbuns e playlists.")
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.horizontal, 32)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .miniPlayerInset()
            } else {
                TrackCollectionView(title: "Offline", subtitle: app.downloadingIds.isEmpty ? nil : "Baixando \(app.downloadingIds.count) faixas…", kind: "Música offline", ids: ids)
            }
        }
    }
}
