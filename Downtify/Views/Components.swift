import SwiftUI

struct CoverView: View {
    @EnvironmentObject var app: AppState
    let trackId: String?
    var size: CGFloat = 48
    var remote: URL? = nil
    @State private var image: UIImage?

    private var pixelSize: Int {
        let px = size * UIScreen.main.scale
        return px <= 150 ? 150 : (px <= 300 ? 300 : 600)
    }

    var body: some View {
        ZStack {
            Color.gray.opacity(0.22)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").foregroundStyle(.secondary).font(.system(size: size * 0.35))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: max(4, size * 0.1)))
        .task(id: "\(trackId ?? "")|\(remote?.absoluteString ?? "")") {
            if let remote {
                image = await ImageLoader.shared.load(remote)
            } else if let trackId {
                image = await app.loadImage(trackId: trackId, size: pixelSize)
            }
        }
    }
}

struct TrackRow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    let track: Track
    @State private var showAddToPlaylist = false
    @State private var showEdit = false

    var body: some View {
        HStack(spacing: 12) {
            CoverView(trackId: track.hasCover ? track.id : nil, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(track.title)
                    .lineLimit(1)
                    .foregroundStyle(player.current?.id == track.id ? Theme.accent : Color.primary)
                Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            if app.downloadingIds.contains(track.id) {
                ProgressView(value: app.downloadProgress[track.id] ?? 0).progressViewStyle(.circular).scaleEffect(0.7)
            } else if app.offlineIds.contains(track.id) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(Theme.accent).font(.caption)
            }
            if app.likedSet.contains(track.id) {
                Image(systemName: "heart.fill").foregroundStyle(Theme.accent).font(.caption)
            }
        }
        .contentShape(Rectangle())
        .contextMenu {
            Button { app.toggleLike(track.id) } label: {
                Label(app.likedSet.contains(track.id) ? "Descurtir" : "Curtir",
                      systemImage: app.likedSet.contains(track.id) ? "heart.slash" : "heart")
            }
            Button { player.enqueueNext(track) } label: { Label("Tocar a seguir", systemImage: "text.insert") }
            if app.canEditPlaylists {
                Button { showAddToPlaylist = true } label: { Label("Adicionar à playlist…", systemImage: "text.badge.plus") }
            }
            Button { showEdit = true } label: { Label("Editar informações…", systemImage: "pencil") }
            if app.offlineIds.contains(track.id) {
                Button(role: .destructive) { app.removeOffline(track.id) } label: { Label("Remover do offline", systemImage: "trash") }
            } else {
                Button { app.downloadOffline(track) } label: { Label("Baixar para offline", systemImage: "arrow.down.circle") }
            }
        }
        .sheet(isPresented: $showEdit) { EditMetadataSheet(track: track).environmentObject(app) }
        .sheet(isPresented: $showAddToPlaylist) {
            AddToPlaylistSheet(trackIds: [track.id]).environmentObject(app)
        }
    }
}

extension View {
    func miniPlayerInset() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { MiniPlayer() }
    }
}
