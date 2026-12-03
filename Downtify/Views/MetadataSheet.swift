import SwiftUI

/// Edita as tags de uma faixa da biblioteca (PATCH /api/v1/tracks/{id}/metadata).
struct EditMetadataSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    let track: Track

    @State private var title = ""
    @State private var artist = ""
    @State private var album = ""
    @State private var albumArtist = ""
    @State private var number = ""
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Informações") {
                    TextField("Título", text: $title)
                    TextField("Artista", text: $artist)
                    TextField("Álbum", text: $album)
                    TextField("Artista do álbum", text: $albumArtist)
                    TextField("Nº da faixa", text: $number).keyboardType(.numberPad)
                }
                if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.footnote) } }
            }
            .navigationTitle("Editar informações")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await save() } } label: { if saving { ProgressView() } else { Text("Salvar") } }
                        .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                title = track.title; artist = track.artist; album = track.album
                albumArtist = track.albumArtist
                number = track.trackNumber > 0 ? String(track.trackNumber) : ""
            }
        }
    }

    private func save() async {
        var changes: [String: Any] = [:]
        if title != track.title { changes["title"] = title }
        if artist != track.artist { changes["artist"] = artist }
        if album != track.album { changes["album"] = album }
        if albumArtist != track.albumArtist { changes["album_artist"] = albumArtist }
        if let n = Int(number), n != track.trackNumber, (1...9999).contains(n) { changes["track_number"] = n }
        guard !changes.isEmpty else { dismiss(); return }
        saving = true
        defer { saving = false }
        if let err = await app.updateMetadata(track, changes: changes) { errorText = err } else { dismiss() }
    }
}
