import SwiftUI
import AVKit

struct MiniPlayer: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    @State private var showFull = false

    var body: some View {
        if let track = player.current {
            VStack(spacing: 0) {
                ProgressView(value: player.duration > 0 ? min(1, player.position / player.duration) : 0)
                    .progressViewStyle(.linear)
                    .scaleEffect(x: 1, y: 0.5)
                HStack(spacing: 12) {
                    // Toda a área da capa + título abre o painel completo.
                    Button { showFull = true } label: {
                        HStack(spacing: 12) {
                            CoverView(trackId: track.hasCover ? track.id : nil, size: 42)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(track.title).font(.subheadline).lineLimit(1)
                                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    Button { player.togglePlay() } label: {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 36, height: 36)
                    }
                    Button { player.next() } label: {
                        Image(systemName: "forward.fill").font(.title3).frame(width: 36, height: 36)
                    }
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            }
            .background(.ultraThinMaterial)
            .sheet(isPresented: $showFull) {
                NowPlayingView()
                    .environmentObject(app)
                    .environmentObject(player)
            }
        }
    }
}

struct NowPlayingView: View {
    enum Page: String, CaseIterable { case cover = "Capa", lyrics = "Letra", queue = "Fila" }

    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    @State private var page = Page.cover
    @State private var dragging = false
    @State private var dragValue = 0.0
    @State private var addToPlaylist: Track?
    @State private var tint: Color = Color(white: 0.2)
    @State private var showSimilar = false

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.bold()) }
                    .buttonStyle(.plain)
                Spacer()
                Picker("Página", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 240)
                Spacer()
                Color.clear.frame(width: 24, height: 24)
            }
            .padding(.horizontal)
            .padding(.top, 12)

            if let t = player.current {
                Group {
                    switch page {
                    case .cover: coverPage(t)
                    case .lyrics: LyricsView(track: t)
                    case .queue: queuePage
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                controls(t)
            } else {
                Spacer()
            }
        }
        .background(TintBackground(tint: tint))
        .task(id: player.current?.id) {
            guard let t = player.current, t.hasCover, let c = await PaletteCache.shared.color(for: t.id, app: app) else { return }
            withAnimation(.easeInOut(duration: 0.6)) { tint = c }
        }
        .sheet(isPresented: $showSimilar) {
            if let t = player.current {
                NavigationStack { SimilarTracksView(artist: t.artist, title: t.title) }
                    .environmentObject(app).environmentObject(player)
            }
        }
        .sheet(item: $addToPlaylist) { t in
            AddToPlaylistSheet(trackIds: [t.id])
                .environmentObject(app)
        }
    }

    private func coverPage(_ t: Track) -> some View {
        VStack(spacing: 18) {
            GeometryReader { geo in
                let side = max(120, min(geo.size.width - 48, geo.size.height))
                CoverView(trackId: t.hasCover ? t.id : nil, size: side)
                    .shadow(radius: 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: 4) {
                Text(t.title).font(.title3.bold()).multilineTextAlignment(.center).lineLimit(2)
                Text(t.artist).foregroundStyle(.secondary).lineLimit(1)
                if !t.album.isEmpty { Text(t.album).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            .padding(.horizontal)
        }
    }

    private func controls(_ t: Track) -> some View {
        VStack(spacing: 14) {
            if page != .cover {
                VStack(spacing: 1) {
                    Text(t.title).font(.subheadline.bold()).lineLimit(1)
                    Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            VStack(spacing: 2) {
                Slider(value: Binding(
                    get: { dragging ? dragValue : player.position },
                    set: { dragValue = $0 }
                ), in: 0...max(player.duration, 1)) { editing in
                    if editing { dragging = true }
                    else { player.seek(to: dragValue); dragging = false }
                }
                HStack {
                    Text(format(dragging ? dragValue : player.position))
                    Spacer()
                    Text(format(player.duration))
                }
                .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)

            HStack(spacing: 40) {
                Button { player.previous() } label: { Image(systemName: "backward.fill").font(.title) }
                Button { player.togglePlay() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 64))
                }
                Button { player.next() } label: { Image(systemName: "forward.fill").font(.title) }
            }
            .buttonStyle(.plain)

            HStack(spacing: 30) {
                if !t.isTransient {
                    Button { app.toggleLike(t.id) } label: {
                        Image(systemName: app.likedSet.contains(t.id) ? "heart.fill" : "heart")
                            .foregroundStyle(app.likedSet.contains(t.id) ? Theme.accent : Color.primary)
                    }
                    Button {
                        if app.offlineIds.contains(t.id) { app.removeOffline(t.id) } else { app.downloadOffline(t) }
                    } label: {
                        Image(systemName: app.offlineIds.contains(t.id) ? "arrow.down.circle.fill" : "arrow.down.circle")
                            .foregroundStyle(app.offlineIds.contains(t.id) ? Theme.accent : Color.primary)
                    }
                    if app.canEditPlaylists {
                        Button { addToPlaylist = t } label: { Image(systemName: "text.badge.plus") }
                    }
                }
                if !t.id.hasPrefix("podcast:") {
                    Button { showSimilar = true } label: { Image(systemName: "sparkles") }
                }
                Menu {
                    ForEach([15, 30, 45, 60], id: \.self) { m in
                        Button("Pausar em \(m) min") { app.setSleepTimer(minutes: m) }
                    }
                    if app.sleepEndsAt != nil { Button("Cancelar timer", role: .destructive) { app.setSleepTimer(minutes: nil) } }
                } label: {
                    Image(systemName: app.sleepEndsAt == nil ? "moon.zzz" : "moon.zzz.fill")
                        .foregroundStyle(app.sleepEndsAt == nil ? Color.primary : Theme.accent)
                }
                AirPlayButton().frame(width: 28, height: 28)
            }
            .font(.title2)
            .buttonStyle(.plain)

            if let err = player.errorMessage {
                Text(err).font(.footnote).foregroundStyle(.red).multilineTextAlignment(.center).padding(.horizontal)
            }
        }
        .padding(.bottom, 16)
    }

    /// Fila: faixa atual e próximas. Toque para pular, botão para remover.
    private var queuePage: some View {
        let start = player.index + 1
        let upcoming = start < player.queue.count ? Array(start..<player.queue.count) : []
        return List {
            if let cur = player.current {
                Section("Tocando agora") {
                    HStack(spacing: 12) {
                        CoverView(trackId: cur.hasCover ? cur.id : nil, size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(cur.title).foregroundStyle(Theme.accent).lineLimit(1)
                            Text(cur.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }
            }
            Section {
                if upcoming.isEmpty {
                    Text("Nada na fila. Segure uma música e escolha “Tocar a seguir”.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(upcoming, id: \.self) { i in
                    let t = player.queue[i]
                    HStack(spacing: 12) {
                        Button { player.jump(to: i) } label: {
                            HStack(spacing: 12) {
                                CoverView(trackId: t.hasCover ? t.id : nil, size: 40)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.title).lineLimit(1)
                                    Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button { player.removeFromQueue(at: i) } label: {
                            Image(systemName: "minus.circle").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } header: {
                Text(upcoming.isEmpty ? "A seguir" : "A seguir · \(upcoming.count) faixas")
            }
        }
        .listStyle(.plain)
    }

    private func format(_ s: Double) -> String {
        guard s.isFinite, s >= 0 else { return "0:00" }
        let total = Int(s)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Botão do AirPlay (alto-falantes, Apple TV, carros compatíveis).
struct AirPlayButton: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = UIColor(Theme.accent)
        v.prioritizesVideoDevices = false
        return v
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
