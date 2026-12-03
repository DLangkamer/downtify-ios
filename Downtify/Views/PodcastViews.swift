import SwiftUI

/// Explica erros de podcast; um 500 é falha do próprio servidor Downtify.
func podcastError(_ error: Error) -> String {
    if case APIError.http(let code, let msg) = error, code >= 500 {
        return "O servidor Downtify respondeu erro interno (\(code))" + (msg.isEmpty ? "." : ": \(msg).") +
            " Isso acontece no servidor, não no app: veja o log do container do Downtify na hora de abrir Podcasts."
    }
    return error.localizedDescription
}

struct PodcastsView: View {
    @EnvironmentObject var app: AppState
    @State private var shows: [PodcastShow] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var searching = false

    var body: some View {
        List {
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
            if !loading && shows.isEmpty && errorText == nil {
                Text("Você ainda não assina nenhum podcast. Toque em + para procurar.").foregroundStyle(.secondary)
            }
            ForEach(shows) { show in
                NavigationLink { PodcastShowView(show: show) } label: {
                    HStack(spacing: 12) {
                        CoverView(trackId: nil, size: 56, remote: show.artworkURL)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(show.name).lineLimit(1)
                            Text(show.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            Text("\(show.downloadedCount) baixados · \(show.episodeCount) episódios").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Podcasts")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { searching = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $searching, onDismiss: { Task { await load() } }) {
            PodcastSearchSheet().environmentObject(app)
        }
        .refreshable { await load() }
        .task { await load() }
        .miniPlayerInset()
    }

    private func load() async {
        guard let client = app.client else { return }
        do { shows = try await client.podcastShows(); errorText = nil }
        catch { errorText = podcastError(error) }
        loading = false
    }
}

struct PodcastShowView: View {
    @EnvironmentObject var app: AppState
    let show: PodcastShow
    @State private var episodes: [PodcastEpisode] = []
    @State private var loading = true
    @State private var busy: Set<Int> = []
    @State private var errorText: String?

    var body: some View {
        List {
            VStack(spacing: 10) {
                CoverView(trackId: nil, size: 200, remote: show.artworkURL).shadow(radius: 14)
                Text(show.name).font(.title2.bold()).multilineTextAlignment(.center)
                if !show.author.isEmpty { Text(show.author).font(.subheadline).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity)
            .listRowSeparator(.hidden)

            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
            ForEach(episodes) { ep in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(ep.title).lineLimit(2).foregroundStyle(ep.played ? Color.secondary : Color.primary)
                        HStack(spacing: 6) {
                            if let d = ep.publishedAt { Text(d.formatted(date: .abbreviated, time: .omitted)) }
                            if ep.duration > 0 { Text("· \(Int(ep.duration / 60)) min") }
                            if ep.position > 10 && !ep.played { Text("· parou em \(Int(ep.position / 60)) min") }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 4)
                    if busy.contains(ep.id) {
                        ProgressView()
                    } else if ep.downloaded {
                        Button { app.playEpisode(ep, show: show) } label: { Image(systemName: "play.circle.fill").font(.title2) }
                            .buttonStyle(.borderless)
                    } else {
                        Button { Task { await download(ep) } } label: { Image(systemName: "arrow.down.circle").font(.title2) }
                            .buttonStyle(.borderless)
                    }
                }
                .swipeActions {
                    if ep.downloaded {
                        Button(role: .destructive) { Task { await remove(ep) } } label: { Label("Remover", systemImage: "trash") }
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
        .miniPlayerInset()
    }

    private func load() async {
        guard let client = app.client else { return }
        do { episodes = try await client.podcastEpisodes(showId: show.id); errorText = nil }
        catch { errorText = podcastError(error) }
        loading = false
    }

    private func download(_ ep: PodcastEpisode) async {
        guard let client = app.client else { return }
        busy.insert(ep.id)
        defer { busy.remove(ep.id) }
        do { _ = try await client.downloadEpisode(id: ep.id); await load() }
        catch { app.banner = "Não consegui baixar o episódio: \(error.localizedDescription)" }
    }

    private func remove(_ ep: PodcastEpisode) async {
        guard let client = app.client else { return }
        do { try await client.removeEpisode(id: ep.id); await load() }
        catch { app.banner = app.accountEnabled ? app.friendlyAccountError(error) : "Para remover é preciso ativar os recursos de conta em Ajustes → Conta." }
    }
}

struct PodcastSearchSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var results: [PodcastSearchResult] = []
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                ForEach(results) { r in
                    HStack(spacing: 12) {
                        CoverView(trackId: nil, size: 48, remote: r.artworkURL)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.name).lineLimit(1)
                            Text(r.author).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if r.feedURL.isEmpty {
                            Text("sem feed").font(.caption2).foregroundStyle(.secondary)
                        } else {
                            Button("Assinar") { Task { await subscribe(r) } }.buttonStyle(.bordered)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .overlay { if busy { ProgressView() } }
            .navigationTitle("Novo podcast")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $text, prompt: "Nome do podcast")
            .onSubmit(of: .search) { Task { await search() } }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fechar") { dismiss() } } }
        }
    }

    private func search() async {
        guard let client = app.client, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        defer { busy = false }
        do { results = try await client.searchPodcasts(text); message = results.isEmpty ? "Nenhum resultado." : nil }
        catch { message = error.localizedDescription }
    }

    private func subscribe(_ r: PodcastSearchResult) async {
        guard let client = app.client else { return }
        do {
            try await client.subscribePodcast(r)
            app.banner = "Assinado: \(r.name)"
            dismiss()
        } catch APIError.http(let code, _) where code == 409 {
            message = "Você já assina este podcast."
        } catch {
            message = app.accountEnabled ? app.friendlyAccountError(error)
                : "Para assinar é preciso ativar os recursos de conta em Ajustes → Conta."
        }
    }
}
