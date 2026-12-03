import SwiftUI

func intervalLabel(_ minutes: Int) -> String {
    if minutes % 1440 == 0 { return minutes == 1440 ? "1 dia" : "\(minutes / 1440) dias" }
    if minutes % 60 == 0 { return "\(minutes / 60) h" }
    return "\(minutes) min"
}

private let intervalChoices = [15, 30, 60, 180, 360, 720, 1440]

/// Monitor: o servidor acompanha playlists e artistas e baixa o que for novo.
struct MonitorView: View {
    @EnvironmentObject var app: AppState
    @State private var watches: [Watch] = []
    @State private var loading = true
    @State private var errorText: String?
    @State private var adding = false
    @State private var accountSheet = false

    var body: some View {
        List {
            if !app.accountEnabled {
                Section {
                    Button { accountSheet = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Ativar recursos de conta", systemImage: "person.badge.key").font(.subheadline.weight(.semibold))
                            Text("O servidor só deixa criar, pausar ou excluir monitores para contas com login. Sem isso você só vê a lista.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section {
                NavigationLink { WantedView() } label: { Label("O que falta dos artistas", systemImage: "square.and.arrow.down.on.square") }
            }
            if loading { HStack { Spacer(); ProgressView(); Spacer() } }
            if let errorText { Text(errorText).font(.footnote).foregroundStyle(.red) }
            if !loading && watches.isEmpty && errorText == nil {
                Text("Nenhum monitor ainda. Toque em + e cole o link de uma playlist ou de um artista.").foregroundStyle(.secondary)
            }
            let artists = watches.filter { $0.isArtist }
            if !artists.isEmpty {
                Section("Artistas") { ForEach(artists) { row($0) } }
            }
            let playlists = watches.filter { !$0.isArtist }
            if !playlists.isEmpty {
                Section("Playlists") { ForEach(playlists) { row($0) } }
            }
        }
        .navigationTitle("Monitor")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { if app.accountEnabled { adding = true } else { accountSheet = true } } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $adding, onDismiss: { Task { await load() } }) { AddWatchSheet().environmentObject(app) }
        .sheet(isPresented: $accountSheet) { AccountSheet().environmentObject(app) }
        .refreshable { await load() }
        .task { await load() }
        .miniPlayerInset()
    }

    private func row(_ w: Watch) -> some View {
        NavigationLink {
            MonitorDetailView(watch: w) { Task { await load() } }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: w.isArtist ? "person.wave.2.fill" : "music.note.list")
                    .foregroundStyle(w.enabled ? Theme.accent : Color.secondary).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(w.name).lineLimit(1)
                    Text(subtitle(w)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    private func subtitle(_ w: Watch) -> String {
        var parts = [w.enabled ? "a cada \(intervalLabel(w.intervalMinutes))" : "pausado"]
        if let d = w.lastChecked {
            parts.append("verificado " + RelativeDateTimeFormatter().localizedString(for: d, relativeTo: Date()))
        } else {
            parts.append("ainda não verificado")
        }
        return parts.joined(separator: " · ")
    }

    private func load() async {
        guard let client = app.client else { return }
        do { watches = try await client.watches(); errorText = nil }
        catch { errorText = error.localizedDescription }
        loading = false
    }
}

struct MonitorDetailView: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State var watch: Watch
    let onChanged: () -> Void

    @State private var detail: WatchDetail?
    @State private var busy = false
    @State private var confirmDelete = false
    @State private var message: String?

    private let kinds = ["album", "single", "ep"]

    var body: some View {
        List {
            Section {
                LabeledContent("Tipo", value: watch.isArtist ? "Artista" : "Playlist")
                LabeledContent("Origem", value: watch.source.isEmpty ? "—" : watch.source.replacingOccurrences(of: "_", with: " ").capitalized)
                LabeledContent("Itens", value: "\(watch.trackCount)")
                if let d = watch.lastChecked {
                    LabeledContent("Última verificação", value: d.formatted(date: .abbreviated, time: .shortened))
                }
            }

            if app.accountEnabled {
                Section("Ações") {
                    Button { Task { await checkNow() } } label: {
                        HStack { Label("Verificar agora", systemImage: "arrow.triangle.2.circlepath"); if busy { Spacer(); ProgressView() } }
                    }.disabled(busy)
                    Toggle("Ativo", isOn: Binding(get: { watch.enabled }, set: { v in Task { await update(["enabled": v]) } }))
                    Picker("Verificar a cada", selection: Binding(get: { watch.intervalMinutes }, set: { v in Task { await update(["interval_minutes": v]) } })) {
                        ForEach(intervalChoices + (intervalChoices.contains(watch.intervalMinutes) ? [] : [watch.intervalMinutes]), id: \.self) { Text(intervalLabel($0)).tag($0) }
                    }
                }
                if watch.isArtist {
                    Section {
                        ForEach(kinds, id: \.self) { k in
                            Toggle(label(k), isOn: Binding(
                                get: { watch.releaseTypes.contains(k) },
                                set: { on in
                                    var set = Set(watch.releaseTypes)
                                    if on { set.insert(k) } else { set.remove(k) }
                                    guard !set.isEmpty else { return }
                                    Task { await update(["release_types": kinds.filter { set.contains($0) }]) }
                                }))
                        }
                        Toggle("Só lançamentos novos", isOn: Binding(get: { watch.newOnly }, set: { v in Task { await update(["new_only": v]) } }))
                    } header: { Text("O que baixar") } footer: { Text("Com “só lançamentos novos”, o que o artista já lançou fica de fora.") }
                }
                Section {
                    Button("Parar de monitorar", role: .destructive) { confirmDelete = true }
                }
            } else {
                Section { Text("Ative os recursos de conta em Ajustes para alterar este monitor.").font(.footnote).foregroundStyle(.secondary) }
            }

            if let message { Section { Text(message).font(.footnote) } }

            if let d = detail {
                if !d.failures.isEmpty {
                    Section("Não encontradas") {
                        ForEach(d.failures) { f in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.name).lineLimit(1)
                                Text("\(f.artist) · \(f.attempts) tentativas").font(.caption).foregroundStyle(.secondary)
                                Text(friendlyError(f.error)).font(.caption2).foregroundStyle(.red).lineLimit(3)
                            }
                        }
                    }
                }
                if !d.tracks.isEmpty {
                    Section("Baixadas por este monitor" + (d.missing > 0 ? " (\(d.missing) ausentes)" : "")) {
                        ForEach(d.tracks) { t in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.title).lineLimit(1)
                                Text(t.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(watch.name)
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Parar de monitorar “\(watch.name)”? As músicas já baixadas continuam na biblioteca.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Parar de monitorar", role: .destructive) { Task { await remove() } }
        }
        .task { await loadDetail() }
        .miniPlayerInset()
    }

    private func label(_ k: String) -> String {
        switch k { case "album": return "Álbuns"; case "single": return "Singles"; default: return "EPs" }
    }

    private func loadDetail() async {
        guard app.accountEnabled, let client = app.client else { return }
        detail = try? await client.watchDetail(id: watch.id)
    }

    private func update(_ changes: [String: Any]) async {
        guard let client = app.client else { return }
        do { watch = try await client.updateWatch(id: watch.id, changes: changes); message = nil; onChanged() }
        catch { message = app.friendlyAccountError(error) }
    }

    private func checkNow() async {
        guard let client = app.client else { return }
        busy = true
        defer { busy = false }
        do {
            let n = try await client.checkWatch(id: watch.id)
            message = n > 0 ? "\(n) faixas novas pedidas ao servidor." : "Nada novo por enquanto."
            await app.loadQueue()
            await loadDetail()
            onChanged()
        } catch { message = app.friendlyAccountError(error) }
    }

    private func remove() async {
        guard let client = app.client else { return }
        do { try await client.deleteWatch(id: watch.id); onChanged(); dismiss() }
        catch { message = app.friendlyAccountError(error) }
    }
}

struct AddWatchSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var interval = 360
    @State private var album = true
    @State private var single = true
    @State private var ep = true
    @State private var newOnly = false
    @State private var busy = false
    @State private var errorText: String?

    private var looksLikeArtist: Bool {
        let u = url.lowercased()
        return u.contains("/artist/") || u.contains("/channel/") || u.contains("/@")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Link do Spotify, Deezer ou YouTube Music", text: $url)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    Picker("Verificar a cada", selection: $interval) {
                        ForEach(intervalChoices, id: \.self) { Text(intervalLabel($0)).tag($0) }
                    }
                } footer: {
                    Text("Playlist: baixa o que entrar nela. Artista: baixa os lançamentos novos (link do artista).")
                }
                if looksLikeArtist {
                    Section("Artista") {
                        Toggle("Álbuns", isOn: $album)
                        Toggle("Singles", isOn: $single)
                        Toggle("EPs", isOn: $ep)
                        Toggle("Só lançamentos novos", isOn: $newOnly)
                    }
                }
                if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.footnote) } }
            }
            .navigationTitle("Novo monitor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await add() } } label: { if busy { ProgressView() } else { Text("Adicionar") } }
                        .disabled(busy || url.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func add() async {
        guard let client = app.client else { return }
        busy = true
        defer { busy = false }
        var kinds: [String]?
        if looksLikeArtist {
            kinds = [album ? "album" : nil, single ? "single" : nil, ep ? "ep" : nil].compactMap { $0 }
            if kinds?.isEmpty == true { errorText = "Escolha ao menos um tipo de lançamento."; return }
        }
        do {
            _ = try await client.addWatch(url: url.trimmingCharacters(in: .whitespacesAndNewlines), intervalMinutes: interval,
                                          releaseTypes: kinds, newOnly: newOnly)
            app.banner = "Monitor criado. O servidor já começou a verificar."
            await app.loadQueue()
            dismiss()
        } catch APIError.http(let code, let msg) {
            switch code {
            case 400: errorText = "Link não reconhecido. Use link de playlist (Spotify, Deezer, YouTube Music) ou de artista."
            case 404: errorText = "Não encontrei esse artista no YouTube Music."
            case 409: errorText = msg.isEmpty ? "Você já monitora isso." : msg
            default: errorText = app.friendlyAccountError(APIError.http(code, msg))
            }
        } catch { errorText = app.friendlyAccountError(error) }
    }
}

/// Liga a sessão de conta (usuário e senha no Keychain) para o que o token do app não permite.
struct AccountSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var user = ""
    @State private var password = ""
    @State private var busy = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Usuário", text: $user).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Senha", text: $password)
                } footer: {
                    Text("Por segurança o servidor limita o token do app. Para criar monitores, seguir artistas e assinar podcasts é preciso entrar com a conta. A senha fica guardada só no Keychain deste iPhone e é enviada apenas ao seu servidor.")
                }
                if let errorText { Section { Text(errorText).foregroundStyle(.red).font(.footnote) } }
            }
            .navigationTitle("Recursos de conta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button { Task { await enable() } } label: { if busy { ProgressView() } else { Text("Ativar") } }
                        .disabled(busy || user.isEmpty || password.isEmpty)
                }
            }
            .onAppear { if user.isEmpty { user = app.username } }
        }
        .presentationDetents([.medium])
    }

    private func enable() async {
        busy = true
        defer { busy = false }
        do { try await app.enableAccount(username: user, password: password); dismiss() }
        catch { errorText = app.friendlyAccountError(error) }
    }
}
