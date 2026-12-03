import SwiftUI

/// Lançamentos que os artistas monitorados têm e a biblioteca ainda não (aba "Wanted" do servidor).
struct WantedView: View {
    @EnvironmentObject var app: AppState
    @State private var feed = WantedFeed()
    @State private var loading = true
    @State private var errorText: String?
    @State private var pollTask: Task<Void, Never>?

    private var running: Bool { feed.job?.running == true }

    var body: some View {
        List {
            if !app.accountEnabled {
                Text("Ative os recursos de conta em Ajustes → Conta para ver o que falta.").foregroundStyle(.secondary)
            } else {
                summary
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
                ForEach(feed.artists) { a in
                    Section {
                        ForEach(a.releases) { r in
                            HStack(spacing: 12) {
                                CoverView(trackId: nil, size: 44, remote: r.coverURL)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.name).lineLimit(1)
                                    Text(detail(r)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(a.name)
                            Spacer()
                            Button { Task { await download(a) } } label: { Label("Baixar o que falta", systemImage: "arrow.down.circle").font(.caption) }
                                .disabled(a.checking || running)
                        }
                    } footer: {
                        if a.unchecked > 0 { Text("\(a.unchecked) lançamentos ainda não foram verificados (use “Verificar todos”).") }
                    }
                }
                if !loading && feed.artists.isEmpty && errorText == nil {
                    Text("Nada faltando nos artistas que você monitora. 🎉").foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("O que falta")
        .refreshable { await load() }
        .task { await load() }
        .onDisappear { pollTask?.cancel() }
        .miniPlayerInset()
    }

    @ViewBuilder private var summary: some View {
        Section {
            if loading && feed.artists.isEmpty { HStack { Spacer(); ProgressView(); Spacer() } }
            LabeledContent("Faixas faltando", value: "\(feed.totalTracks)")
            LabeledContent("Lançamentos incompletos", value: "\(feed.totalReleases)")
            if let job = feed.job, job.running {
                VStack(alignment: .leading, spacing: 6) {
                    Text(job.kind == "download" ? "Baixando o que falta…" : "Verificando artistas…").font(.subheadline.weight(.semibold))
                    ProgressView(value: job.total > 0 ? Double(job.done) / Double(job.total) : 0)
                    Text("\(job.done) de \(job.total)" + (job.current.isEmpty ? "" : " · \(job.current)")).font(.caption).foregroundStyle(.secondary)
                    Button("Parar", role: .destructive) { Task { await stop() } }.font(.footnote)
                }
            } else {
                Button { Task { await start(download: false) } } label: { Label("Verificar todos", systemImage: "magnifyingglass") }
                Button { Task { await start(download: true) } } label: { Label("Baixar tudo que falta", systemImage: "arrow.down.circle.fill") }
                    .disabled(feed.artists.isEmpty)
            }
        } footer: {
            Text("“Verificar” só confere o que você já tem. “Baixar” pede ao servidor as faixas que faltam; acompanhe na aba Buscar → Fila.")
        }
    }

    private func detail(_ r: WantedRelease) -> String {
        var parts: [String] = []
        if !r.year.isEmpty { parts.append(r.year) }
        parts.append(r.checked ? "\(r.have) de \(r.total) faixas" : "não verificado")
        parts.append(r.state == "missing" ? "falta tudo" : "incompleto")
        return parts.joined(separator: " · ")
    }

    private func load() async {
        guard app.accountEnabled, let client = app.client else { loading = false; return }
        do { feed = try await client.wanted(); errorText = nil }
        catch { errorText = app.friendlyAccountError(error) }
        loading = false
        if running { poll() }
    }

    private func poll() {
        pollTask?.cancel()
        pollTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let client = app.client else { return }
                let job = try? await client.wantedJob()
                if job?.running != true {
                    await load()
                    await app.loadQueue()
                    return
                }
                feed.job = job
            }
        }
    }

    private func start(download: Bool) async {
        guard let client = app.client else { return }
        do {
            if download { try await client.wantedDownloadAll() } else { try await client.wantedCheckAll() }
            await load()
            if feed.job?.running != true { poll() }
        } catch APIError.http(let code, _) where code == 409 {
            errorText = "Já existe uma verificação ou download em andamento no servidor."
        } catch { errorText = app.friendlyAccountError(error) }
    }

    private func stop() async {
        try? await app.client?.wantedStop()
        await load()
    }

    private func download(_ a: WantedArtist) async {
        guard let client = app.client else { return }
        do {
            try await client.downloadMissing(watchId: a.watchId)
            app.banner = "Pedido enviado: faltantes de \(a.name)."
            await app.loadQueue()
        } catch APIError.http(let code, _) where code == 409 {
            app.banner = "\(a.name) já está sendo verificado."
        } catch { app.banner = app.friendlyAccountError(error) }
    }
}
