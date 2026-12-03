import SwiftUI

/// Buscar músicas no catálogo do servidor (YouTube Music etc.), pedir download e acompanhar a fila.
/// Como funciona:
///   1. Texto -> GET /api/songs/search (até 20 músicas) ; link -> GET /api/url/resolve (faixa/álbum/playlist)
///   2. Baixar -> POST /api/download/url (uma) ou /api/download/batch (várias)
///   3. O servidor baixa e vai avisando pelo WebSocket (progresso); ao terminar, a biblioteca é sincronizada
///   4. A faixa aparece na Biblioteca e pode ser baixada para o iPhone (offline)
struct SearchView: View {
    @EnvironmentObject var app: AppState

    enum Page { case results, queue }

    @State private var page = Page.results
    @State private var text = ""
    @State private var results: [SongInfo] = []
    @State private var resolved: ResolvedURL?
    @State private var resolvedURL = ""
    @State private var busy = false
    @State private var searched = false
    @State private var searchTask: Task<Void, Never>?
    @State private var showDone = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Página", selection: $page) {
                    Text("Resultados").tag(Page.results)
                    Text(app.activeJobCount == 0 ? "Fila" : "Fila (\(app.activeJobCount))").tag(Page.queue)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.bottom, 8)

                List {
                    if page == .results { resultsContent } else { queueContent }
                }
                .listStyle(.plain)
                .refreshable { await app.loadQueue() }
            }
            .navigationTitle("Buscar")
            .searchable(text: $text, prompt: "Música, artista ou link")
            .onSubmit(of: .search) {
                searchTask?.cancel()
                Task { await run() }
            }
            .onChange(of: text) { new in
                searchTask?.cancel()
                if new.trimmingCharacters(in: .whitespaces).isEmpty {
                    results = []; resolved = nil; searched = false
                    return
                }
                // Busca sozinha 0,7 s depois de parar de digitar.
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 700_000_000)
                    if !Task.isCancelled { await run() }
                }
            }
            .task {
                // Reforço do WebSocket: atualiza a fila enquanto a aba está aberta.
                while !Task.isCancelled {
                    await app.loadQueue()
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                }
            }
            .miniPlayerInset()
        }
    }

    // MARK: Resultados

    private var resultRows: [SongInfo] { resolved?.tracks ?? results }

    @ViewBuilder private var resultsContent: some View {
        if let resolved {
            HStack(spacing: 12) {
                CoverView(trackId: nil, size: 56, remote: resolved.coverURL.flatMap { URL(string: $0) })
                VStack(alignment: .leading, spacing: 2) {
                    Text(resolved.name).font(.headline).lineLimit(2)
                    Text("\(resolved.kind.capitalized) · \(resolved.tracks.count) faixas")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !resolved.tracks.isEmpty {
                Button {
                    Task { await app.requestBatch(resolved, sourceURL: resolvedURL) }
                    page = .queue
                } label: {
                    Label("Baixar tudo no servidor", systemImage: "arrow.down.to.line").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }

        ForEach(resultRows) { song in
            SongResultRow(song: song)
        }

        if busy {
            HStack { Spacer(); ProgressView("Buscando…"); Spacer() }.listRowSeparator(.hidden)
        } else if resultRows.isEmpty && resolved == nil {
            VStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.largeTitle).foregroundStyle(.secondary)
                Text(searched ? "Nada encontrado" : "Busque uma música ou cole um link").font(.headline)
                Text("Aceita links do Spotify e do YouTube Music (faixa, álbum ou playlist).")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: Fila (agrupada)

    @ViewBuilder private var queueContent: some View {
        let active = app.activeJobs
        let waiting = app.waitingJobs
        let failed = app.failedJobs
        let done = app.doneJobs

        if active.isEmpty && waiting.isEmpty && failed.isEmpty && done.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "tray").font(.largeTitle).foregroundStyle(.secondary)
                Text("Fila do servidor vazia").font(.headline)
                Text("Os pedidos de download aparecem aqui com o progresso em tempo real.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
            .listRowSeparator(.hidden)
        } else {
            if !active.isEmpty {
                Section("Baixando agora") { ForEach(active) { QueueRow(job: $0) } }
            }
            if !waiting.isEmpty {
                Section("Na fila (\(waiting.count))") { ForEach(waiting) { QueueRow(job: $0) } }
            }
            if !failed.isEmpty {
                Section("Com erro (\(failed.count))") { ForEach(failed) { QueueRow(job: $0) } }
            }
            if !done.isEmpty {
                Section {
                    DisclosureGroup("Concluídos (\(done.count))", isExpanded: $showDone) {
                        ForEach(done) { QueueRow(job: $0) }
                    }
                }
            }
            if !failed.isEmpty || !done.isEmpty {
                Button("Limpar concluídos e erros") { app.clearFinished() }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func run() async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let client = app.client else { return }
        page = .results
        busy = true
        defer { busy = false }
        results = []; resolved = nil
        do {
            if q.lowercased().hasPrefix("http") {
                resolved = try await client.resolve(url: q)
                resolvedURL = q
            } else {
                results = try await client.search(query: q)
            }
            searched = true
        } catch {
            if (error as? URLError)?.code != .cancelled { app.handle(error) }
        }
    }
}

// MARK: - Linha de resultado, com o estado da música

struct SongResultRow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    let song: SongInfo
    var songs: [SongInfo] = []

    var body: some View {
        let job = app.job(for: song)
        let inLibrary = app.libraryTrack(title: song.title, artist: song.artist)
        let status = statusText(job: job, inLibrary: inLibrary)

        HStack(spacing: 12) {
            CoverView(trackId: nil, size: 44, remote: song.coverURL)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).lineLimit(1)
                Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let status { Text(status.0).font(.caption2).foregroundStyle(status.1).lineLimit(2) }
            }
            Spacer(minLength: 4)
            trailing(job: job, inLibrary: inLibrary)
        }
    }

    private func statusText(job: QueueJob?, inLibrary: Track?) -> (String, Color)? {
        if let job {
            switch job.status {
            case "downloading": return ("Baixando \(Int(fraction(job) * 100))%", Theme.accent)
            case "done": return ("Baixada · já está na biblioteca", Theme.accent)
            case "error": return (friendlyError(job.message), .red)
            default: return (job.position.map { "Na fila · posição \($0)" } ?? "Na fila", .secondary)
            }
        }
        if inLibrary != nil { return ("Já está na biblioteca", Theme.accent) }
        return nil
    }

    @ViewBuilder private func trailing(job: QueueJob?, inLibrary: Track?) -> some View {
        if let job, job.status == "error" {
            Button { Task { await app.retry(job) } } label: { Image(systemName: "arrow.clockwise.circle").font(.title2) }
                .buttonStyle(.borderless)
        } else if let job, job.status == "downloading" {
            ProgressView(value: fraction(job)).progressViewStyle(.circular)
        } else if let job, job.status != "done" {
            Image(systemName: "clock").foregroundStyle(.secondary)
        } else if let t = app.libraryTrack(filename: job?.filename) ?? inLibrary {
            Button { player.play([t]) } label: { Image(systemName: "play.circle.fill").font(.title2) }
                .buttonStyle(.borderless)
        } else if job != nil {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).font(.title2)
        } else {
HStack(spacing: 14) {
                Button { app.playPreview(song, queue: songs.isEmpty ? nil : songs) } label: { Image(systemName: "play.circle").font(.title2) }
                    .buttonStyle(.borderless)
                Button { Task { await app.requestDownload(song) } } label: { Image(systemName: "arrow.down.circle").font(.title2) }
                    .buttonStyle(.borderless)
                    .disabled(song.url == nil)
            }
        }
    }
}

func fraction(_ job: QueueJob) -> Double { min(1, max(0, job.progress > 1 ? job.progress / 100 : job.progress)) }

func friendlyError(_ message: String) -> String {
    if message.localizedCaseInsensitiveContains("Sign in to confirm") {
        return "O YouTube bloqueou o servidor (verificação anti-robô). É preciso configurar cookies do YouTube no Downtify."
    }
    return message.isEmpty ? "Falhou. Toque em tentar de novo." : message
}

// MARK: - Linha da fila

struct QueueRow: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var player: PlayerManager
    let job: QueueJob

    var body: some View {
        HStack(spacing: 12) {
            CoverView(trackId: nil, size: 44, remote: job.song.coverURL)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.song.title).lineLimit(1)
                Text(job.song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if job.status == "downloading" { ProgressView(value: fraction(job)) }
                if job.status == "error" {
                    Text(friendlyError(job.message)).font(.caption2).foregroundStyle(.red).lineLimit(4)
                } else if !job.message.isEmpty && job.status != "done" {
                    Text(job.message).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
                if let provider = job.provider, job.status != "done" {
                    Text(provider).font(.caption2).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var trailing: some View {
        switch job.status {
        case "done":
            if let t = app.libraryTrack(filename: job.filename) ?? app.libraryTrack(title: job.song.title, artist: job.song.artist) {
                Button { player.play([t]) } label: { Image(systemName: "play.circle.fill").font(.title2) }
                    .buttonStyle(.borderless)
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
            }
        case "error":
            Button { Task { await app.retry(job) } } label: { Image(systemName: "arrow.clockwise.circle").font(.title2) }
                .buttonStyle(.borderless)
        case "downloading":
            Text("\(Int(fraction(job) * 100))%").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        default:
            if let p = job.position { Text("#\(p)").font(.caption).foregroundStyle(.secondary) }
            else { Image(systemName: "clock").foregroundStyle(.secondary) }
        }
    }
}
