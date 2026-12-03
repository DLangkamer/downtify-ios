import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager

    private var greeting: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 5..<12: return "Bom dia"
        case 12..<18: return "Boa tarde"
        default: return "Boa noite"
        }
    }

    private var playedIds: [String] { app.recentlyPlayed.filter { app.tracks[$0] != nil } }
    private var userPlaylists: [PlaylistDTO] { app.playlists.filter { !$0.liked } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(app.username.isEmpty ? greeting : "\(greeting), \(app.username)")
                            .font(.largeTitle.bold())
                        Text("\(app.tracks.count) músicas na sua biblioteca")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)

                    shortcuts

                    if app.activeJobCount > 0 || !app.failedJobs.isEmpty { downloadsCard }

                    smartLists

                    TrackShelf(title: "Tocados recentemente", ids: playedIds,
                               emptyText: "Toque uma música e ela aparece aqui.")
                    TrackShelf(title: "Adicionados recentemente", ids: app.recentlyAddedIds,
                               emptyText: app.isSyncing ? "Sincronizando…" : "Nada adicionado ainda.")
                    playlistsShelf
                }
                .padding(.vertical)
            }
            .navigationTitle("Início")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable { await app.syncAll() }
            .navigationDestination(for: PlaylistDTO.self) { p in
                PlaylistDetailView(name: p.name)
            }
            .miniPlayerInset()
        }
    }

    // MARK: Playlists inteligentes

    private var smartLists: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Para você").font(.title3.bold()).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(AppState.SmartList.allCases) { l in
                        let ids = app.smartIds(l)
                        NavigationLink {
                            TrackCollectionView(title: l.title, subtitle: l.subtitle, kind: "Playlist inteligente", ids: ids)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Image(systemName: l.icon).font(.title2).foregroundStyle(Theme.accent)
                                Spacer(minLength: 0)
                                Text(l.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text("\(ids.count) faixas").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(width: 130, height: 100, alignment: .leading)
                            .padding(12)
                            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: Atalhos

    private var shortcuts: some View {
        HStack(spacing: 12) {
            NavigationLink {
                TrackCollectionView(title: "Curtidas", kind: "Playlist", ids: app.likedIds)
            } label: { ShortcutCard(icon: "heart.fill", title: "Curtidas") }
            .buttonStyle(.plain)

            Button {
                player.playShuffled(app.tracks(for: app.sortedTrackIds))
            } label: { ShortcutCard(icon: "shuffle", title: "Aleatório") }
            .buttonStyle(.plain)
            .disabled(app.tracks.isEmpty)

            NavigationLink { OfflineContent() } label: { ShortcutCard(icon: "arrow.down.circle.fill", title: "Offline") }
                .buttonStyle(.plain)

            NavigationLink { PodcastsView() } label: { ShortcutCard(icon: "mic.fill", title: "Podcasts") }
                .buttonStyle(.plain)
        }
        .padding(.horizontal)
    }

    private var downloadsCard: some View {
        Button { app.selectedTab = 2 } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill").font(.title2).foregroundStyle(Theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Downloads no servidor").font(.subheadline.bold())
                    Text(app.queueSummary).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .padding(.horizontal)
    }

    // MARK: Playlists

    @ViewBuilder private var playlistsShelf: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Suas playlists").font(.title3.bold()).padding(.horizontal)
            if userPlaylists.isEmpty {
                Text("Nenhuma playlist ainda.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(userPlaylists) { p in
                            NavigationLink(value: p) {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverView(trackId: p.trackIds.first(where: { app.tracks[$0]?.hasCover == true }), size: 130)
                                    Text(p.name).font(.footnote.weight(.medium)).lineLimit(1)
                                    Text("\(p.count) faixas").font(.caption).foregroundStyle(.secondary)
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
}

struct ShortcutCard: View {
    let icon: String
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.title2).foregroundStyle(Theme.accent)
            Text(title).font(.footnote).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
    }
}

/// Fileira horizontal de capas: toque numa faixa para tocar a lista a partir dela.
struct TrackShelf: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    let title: String
    let ids: [String]
    let emptyText: String

    var body: some View {
        let shown = Array(ids.compactMap { app.tracks[$0] }.prefix(20))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.title3.bold())
                Spacer()
                if ids.count > shown.count || shown.count > 8 {
                    NavigationLink {
                        TrackCollectionView(title: title, ids: ids)
                    } label: { Text("Ver tudo").font(.footnote) }
                }
            }
            .padding(.horizontal)

            if shown.isEmpty {
                Text(emptyText).font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { i, t in
                            Button { player.play(shown, startAt: i) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    CoverView(trackId: t.hasCover ? t.id : nil, size: 130)
                                    Text(t.title)
                                        .font(.footnote.weight(.medium)).lineLimit(1)
                                        .foregroundStyle(player.current?.id == t.id ? Theme.accent : Color.primary)
                                    Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
}
