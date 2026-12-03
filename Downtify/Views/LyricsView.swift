import SwiftUI

/// Letra sincronizada (LRC) com destaque da linha atual, rolagem automática e toque para pular.
/// Se o servidor só tiver letra simples, mostra o texto sem sincronia.
struct LyricsView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    let track: Track

    @State private var lyrics: TrackLyrics?
    @State private var loading = true

    private var activeIndex: Int? {
        guard let l = lyrics, !l.synced.isEmpty else { return nil }
        let t = player.position + 0.3
        var found: Int?
        for line in l.synced {
            if line.time <= t { found = line.id } else { break }
        }
        return found
    }

    var body: some View {
        Group {
            if loading {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let l = lyrics, !l.synced.isEmpty {
                synced(l)
            } else if let plain = lyrics?.plain, !plain.isEmpty {
                ScrollView {
                    Text(plain)
                        .font(.title3)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "text.quote").font(.largeTitle).foregroundStyle(.secondary)
                    Text("Sem letra para esta música").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: track.id) {
            loading = true
            lyrics = nil
            lyrics = await app.loadLyrics(for: track.id)
            loading = false
        }
    }

    private func synced(_ l: TrackLyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    Color.clear.frame(height: 40)
                    ForEach(l.synced) { line in
                        let active = line.id == activeIndex
                        Text(line.text.isEmpty ? "♪" : line.text)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(active ? Color.primary : Color.secondary.opacity(0.55))
                            .scaleEffect(active ? 1.0 : 0.96, anchor: .leading)
                            .animation(.easeOut(duration: 0.2), value: active)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .onTapGesture { player.seek(to: line.time) }
                            .id(line.id)
                    }
                    Color.clear.frame(height: 120)
                }
                .padding(.horizontal, 24)
            }
            .onChange(of: activeIndex) { idx in
                guard let idx else { return }
                withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(idx, anchor: .center) }
            }
        }
    }
}
