import SwiftUI

/// Cabeçalho estilo Spotify: capa grande, nome, detalhes e botões de ação sobre um degradê da cor da capa.
struct CollectionHeader<MenuContent: View>: View {
    @EnvironmentObject var app: AppState
    let kind: String
    let title: String
    var subtitle: String? = nil
    let meta: String
    let coverTrackId: String?
    let tint: Color
    let canPlay: Bool
    let onPlay: () -> Void
    let onShuffle: () -> Void
    let onDownload: () -> Void
    @ViewBuilder let menu: () -> MenuContent

    private var coverSize: CGFloat { min(UIScreen.main.bounds.width * 0.66, 320) }

    var body: some View {
        VStack(spacing: 16) {
            CoverView(trackId: coverTrackId, size: coverSize)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 10)
                .padding(.top, 8)

            VStack(spacing: 4) {
                if !kind.isEmpty {
                    Text(kind.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).tracking(1)
                }
                Text(title).font(.title.bold()).multilineTextAlignment(.center).lineLimit(3)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(2)
                }
                Text(meta).font(.footnote).foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            HStack(spacing: 22) {
                Button(action: onDownload) { Image(systemName: "arrow.down.circle").font(.title) }
                    .accessibilityLabel("Baixar tudo para offline")
                Button(action: onShuffle) { Image(systemName: "shuffle").font(.title2) }
                    .accessibilityLabel("Tocar em ordem aleatória")
                Menu { menu() } label: { Image(systemName: "ellipsis.circle").font(.title) }
                Spacer()
                Button(action: onPlay) {
                    Image(systemName: "play.fill")
                        .font(.title2.bold()).foregroundStyle(.black)
                        .frame(width: 58, height: 58)
                        .background(Theme.accent, in: Circle())
                }
                .accessibilityLabel("Tocar")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.primary)
            .disabled(!canPlay)
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
    }
}

/// Degradê de fundo com a cor da capa (some para o preto embaixo).
struct TintBackground: View {
    let tint: Color
    var body: some View {
        LinearGradient(colors: [tint.opacity(0.85), tint.opacity(0.35), Color.black], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.5), value: tint)
    }
}

func collectionMeta(_ tracks: [Track]) -> String {
    let secs = tracks.reduce(0.0) { $0 + $1.duration }
    let mins = Int((secs / 60).rounded())
    let count = "\(tracks.count) \(tracks.count == 1 ? "faixa" : "faixas")"
    if mins <= 0 { return count }
    if mins >= 60 { return "\(count) · \(mins / 60) h \(mins % 60) min" }
    return "\(count) · \(mins) min"
}

/// Lista de faixas com cabeçalho grande. Usada por álbum, artista, curtidas e offline.
struct TrackCollectionView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    let title: String
    var subtitle: String? = nil
    var kind: String = ""
    let ids: [String]

    @State private var tint: Color = Color(white: 0.25)
    @State private var buy = false
    private var tracks: [Track] { app.tracks(for: ids) }
    private var coverId: String? { tracks.first(where: { $0.hasCover })?.id }
    private var artistName: String? { tracks.first?.artist }

    var body: some View {
        List {
            CollectionHeader(kind: kind, title: title, subtitle: subtitle, meta: collectionMeta(tracks),
                             coverTrackId: coverId, tint: tint, canPlay: !tracks.isEmpty,
                             onPlay: { player.play(tracks) },
                             onShuffle: { player.playShuffled(tracks) },
                             onDownload: { app.downloadOffline(ids: ids) }) {
                if let artist = artistName, !artist.isEmpty, kind == "Álbum" || kind == "Artista" {
                    NavigationLink { SimilarTracksView(artist: artist, title: kind == "Álbum" ? nil : tracks.first?.title) } label: {
                        Label("Músicas parecidas", systemImage: "sparkles")
                    }
                    Button { buy = true } label: { Label("Apoiar o artista", systemImage: "heart.circle") }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                ForEach(Array(tracks.enumerated()), id: \.offset) { i, t in
                    Button { player.play(tracks, startAt: i) } label: { TrackRow(track: t) }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(TintBackground(tint: tint))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: coverId) {
            if let id = coverId, let c = await PaletteCache.shared.color(for: id, app: app) { tint = c }
        }
        .sheet(isPresented: $buy) {
            if let artist = artistName {
                BuyLinksSheet(artist: artist, title: nil, album: kind == "Álbum" ? title : nil)
            }
        }
        .miniPlayerInset()
    }
}

/// Onde comprar para apoiar o artista (GET /api/buy).
struct BuyLinksSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let artist: String
    let title: String?
    let album: String?

    @State private var links: [BuyLink] = []
    @State private var loading = true
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if loading { ProgressView() }
                if failed { Text("Não foi possível buscar as lojas agora.").foregroundStyle(.secondary) }
                ForEach(links) { l in
                    Button {
                        if let u = URL(string: l.url) { openURL(u) }
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.label).foregroundStyle(Color.primary)
                                Text(l.match ? "Abre direto no item" : "Abre uma busca").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let p = l.price { Text(String(format: "%.2f %@", p, l.currency)).font(.footnote).foregroundStyle(.secondary) }
                            Image(systemName: "arrow.up.right.square").foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Apoiar \(artist)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
            .task {
                do { links = try await app.client?.buyLinks(artist: artist, title: title, album: album) ?? [] }
                catch { failed = true }
                loading = false
            }
        }
        .presentationDetents([.medium, .large])
    }
}
