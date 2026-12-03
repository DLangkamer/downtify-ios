import SwiftUI

/// Detalhe de uma playlist, com edição quando ela é manual e do usuário.
struct PlaylistDetailView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    @Environment(\.dismiss) private var dismiss
    let name: String

    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmDelete = false

    private var playlist: PlaylistDTO? { app.playlists.first { $0.name == name } }
    private var canEdit: Bool {
        guard let p = playlist else { return false }
        return app.canEditPlaylists && p.manual && !p.liked && (p.mine || p.owner == nil)
    }

    /// Faixas na ordem da playlist (um id pode aparecer mais de uma vez).
    private var entries: [(offset: Int, track: Track, occurrence: Int)] {
        guard let p = playlist else { return [] }
        var seen: [String: Int] = [:]
        var out: [(Int, Track, Int)] = []
        for (i, id) in p.trackIds.enumerated() {
            let occ = seen[id, default: 0]
            seen[id] = occ + 1
            if let t = app.tracks[id] { out.append((i, t, occ)) }
        }
        return out.map { (offset: $0.0, track: $0.1, occurrence: $0.2) }
    }

    @State private var tint: Color = Color(white: 0.25)
    @State private var editMode = EditMode.inactive

    private var coverId: String? { playlist?.trackIds.first(where: { app.tracks[$0]?.hasCover == true }) }

    var body: some View {
        let items = entries
        let tracks = items.map { $0.track }
        let canReorder = canEdit && items.count == (playlist?.trackIds.count ?? -1)
        let moveAction: ((IndexSet, Int) -> Void)? = canReorder ? { (from: IndexSet, to: Int) in
            var ids = items.map { $0.track.id }
            ids.move(fromOffsets: from, toOffset: to)
            Task { await app.reorderPlaylist(name, trackIds: ids) }
        } : nil
        List {
            CollectionHeader(kind: "Playlist", title: playlist?.name ?? name,
                             subtitle: ownerLine, meta: collectionMeta(tracks),
                             coverTrackId: coverId, tint: tint, canPlay: !tracks.isEmpty,
                             onPlay: { player.play(tracks) },
                             onShuffle: { player.playShuffled(tracks) },
                             onDownload: { app.downloadOffline(ids: tracks.map { $0.id }) }) {
                if canEdit {
                    Button { newName = name; renaming = true } label: { Label("Renomear", systemImage: "pencil") }
                    if canReorder {
                        Button { withAnimation { editMode = editMode == .active ? .inactive : .active } } label: {
                            Label(editMode == .active ? "Concluir ordem" : "Reordenar", systemImage: "arrow.up.arrow.down")
                        }
                    }
                    if app.canDeletePlaylists {
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Excluir playlist", systemImage: "trash") }
                    }
                }
                Button { app.setAutoOffline(playlist: name, on: !app.isAutoOffline(playlist: name)) } label: {
                    Label(app.isAutoOffline(playlist: name) ? "Parar de manter offline" : "Manter sempre offline",
                          systemImage: app.isAutoOffline(playlist: name) ? "icloud.slash" : "arrow.down.circle")
                }
                if let artist = tracks.first?.artist, !artist.isEmpty {
                    NavigationLink { SimilarTracksView(artist: artist, title: tracks.first?.title) } label: {
                        Label("Músicas parecidas", systemImage: "sparkles")
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            Section {
                ForEach(items, id: \.offset) { item in
                    Button { player.play(tracks, startAt: items.firstIndex { $0.offset == item.offset } ?? 0) } label: {
                        TrackRow(track: item.track)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .swipeActions(edge: .trailing) {
                        if canEdit {
                            Button(role: .destructive) {
                                Task { await app.removeFromPlaylist(name, trackId: item.track.id, occurrence: item.occurrence) }
                            } label: { Label("Remover", systemImage: "minus.circle") }
                        }
                    }
                }
                .onMove(perform: moveAction)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(TintBackground(tint: tint))
        .environment(\.editMode, $editMode)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: coverId) {
            if let id = coverId, let c = await PaletteCache.shared.color(for: id, app: app) { tint = c }
        }
        .alert("Renomear playlist", isPresented: $renaming) {
            TextField("Nome", text: $newName)
            Button("Cancelar", role: .cancel) {}
            Button("Salvar") { Task { await app.renamePlaylist(name, to: newName); dismiss() } }
        }
        .confirmationDialog("Excluir “\(name)”? As músicas continuam na biblioteca.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Excluir", role: .destructive) { Task { await app.deletePlaylist(name); dismiss() } }
        }
        .overlay {
            if playlist != nil && tracks.isEmpty {
                Text("Playlist vazia. Segure uma música e escolha “Adicionar à playlist”.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center).padding()
            }
        }
        .miniPlayerInset()
    }

    private var ownerLine: String? {
        guard let p = playlist, !(p.mine || p.owner == nil), let o = p.owner else { return nil }
        return "de \(o)"
    }
}

/// Escolhe (ou cria) a playlist que vai receber as faixas.
struct AddToPlaylistSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let trackIds: [String]

    @State private var creating = false
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Button { creating = true } label: { Label("Nova playlist…", systemImage: "plus") }
                ForEach(app.editablePlaylists) { p in
                    Button {
                        Task { await app.addToPlaylist(p.name, trackIds: trackIds); dismiss() }
                    } label: {
                        HStack {
                            Text(p.name).foregroundStyle(Color.primary)
                            Spacer()
                            Text("\(p.count)").foregroundStyle(.secondary).font(.caption)
                        }
                    }
                }
            }
            .navigationTitle("Adicionar à playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } }
            }
            .alert("Nova playlist", isPresented: $creating) {
                TextField("Nome", text: $newName)
                Button("Cancelar", role: .cancel) { newName = "" }
                Button("Criar") {
                    let n = newName
                    Task {
                        if await app.createPlaylist(name: n) { await app.addToPlaylist(n.trimmingCharacters(in: .whitespacesAndNewlines), trackIds: trackIds) }
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
