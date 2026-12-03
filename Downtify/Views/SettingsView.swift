import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var app: AppState
    @State private var confirmSignOut = false
    @State private var confirmClearOffline = false
    @State private var accountSheet = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Servidor") {
                    LabeledContent("Nome", value: app.serverInfo?.name ?? "—")
                    LabeledContent("Endereço", value: app.client?.baseURL ?? "—")
                    if let v = app.serverInfo?.version { LabeledContent("Versão", value: v) }
                    if !app.username.isEmpty { LabeledContent("Usuário", value: app.username) }
                    LabeledContent("Faixas na biblioteca", value: "\(app.tracks.count)")
                    Button {
                        Task { await app.syncLibrary(force: true); await app.loadPlaylists() }
                    } label: {
                        HStack { Text("Ressincronizar biblioteca"); if app.isSyncing { Spacer(); ProgressView() } }
                    }
                }

                Section {
                    Picker("No Wi-Fi", selection: $app.wifiQuality) {
                        ForEach(CellularQuality.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Em dados móveis", selection: $app.cellularQuality) {
                        ForEach(CellularQuality.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    Text("Qualidade do streaming")
                } footer: {
                    Text("Em “Original” o arquivo toca como está no servidor. Formatos que o iPhone não toca (Opus/OGG) são convertidos automaticamente em MP3.")
                }

                Section {
                    if app.accountEnabled {
                        Label("Ativado", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.accent)
                        Button("Desativar e apagar a senha do Keychain", role: .destructive) { app.disableAccount() }
                    } else {
                        Button("Ativar recursos de conta") { accountSheet = true }
                    }
                } header: {
                    Text("Conta")
                } footer: {
                    Text("Necessário para criar monitores, seguir artistas e assinar podcasts: o servidor não libera isso ao token do app.")
                }
                .sheet(isPresented: $accountSheet) { AccountSheet().environmentObject(app) }

                Section {
                    Toggle("Normalizar volume", isOn: $app.normalizeVolume)
                } header: {
                    Text("Reprodução")
                } footer: {
                    Text("Usa o perfil de loudness calculado pelo servidor para baixar o volume de faixas muito altas. Letras aparecem no painel do player, na aba “Letra”.")
                }

                Section {
                    Label("Suporte a CarPlay incluído", systemImage: "car.fill")
                } header: {
                    Text("Apple CarPlay")
                } footer: {
                    Text("No iPhone real o CarPlay só aparece se o app for assinado com a permissão de áudio do CarPlay, que a Apple libera por conta de desenvolvedor paga. Veja o README.")
                }

                Section("Offline") {
                    NavigationLink { AutoOfflineView() } label: {
                        HStack {
                            Text("Offline automático")
                            Spacer()
                            Text(app.autoOfflineLiked || !app.autoOfflinePlaylists.isEmpty ? "Ligado" : "Desligado").foregroundStyle(.secondary)
                        }
                    }
                    LabeledContent("Músicas baixadas", value: "\(app.offlineIds.count)")
                    LabeledContent("Espaço usado", value: ByteCountFormatter.string(fromByteCount: app.offlineBytes, countStyle: .file))
                    Button("Apagar todos os downloads", role: .destructive) { confirmClearOffline = true }
                        .disabled(app.offlineIds.isEmpty && app.downloadingIds.isEmpty)
                }

                Section {
                    Button("Sair deste servidor", role: .destructive) { confirmSignOut = true }
                }
            }
            .navigationTitle("Ajustes")
            .confirmationDialog("Sair deste servidor?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sair", role: .destructive) { app.signOut() }
            }
            .confirmationDialog("Apagar todas as músicas baixadas?", isPresented: $confirmClearOffline, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) { app.removeAllOffline() }
            }
            .miniPlayerInset()
        }
    }
}
