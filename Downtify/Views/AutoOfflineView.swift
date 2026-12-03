import SwiftUI

/// Escolhe o que fica sempre baixado no iPhone.
struct AutoOfflineView: View {
    @EnvironmentObject var app: AppState

    private let limits = [1, 2, 5, 10, 20, 0]

    var body: some View {
        Form {
            Section {
                Toggle("Músicas curtidas", isOn: $app.autoOfflineLiked)
                ForEach(app.playlists.filter { !$0.liked }) { p in
                    Toggle(isOn: Binding(get: { app.isAutoOffline(playlist: p.name) },
                                         set: { app.setAutoOffline(playlist: p.name, on: $0) })) {
                        VStack(alignment: .leading) { Text(p.name); Text("\(p.count) faixas").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            } header: {
                Text("Manter baixado")
            } footer: {
                Text("Músicas novas dessas fontes são baixadas sozinhas; as que saírem delas são removidas do iPhone. Downloads que você fez à mão nunca são apagados.")
            }

            Section {
                Picker("Limite de espaço", selection: $app.autoOfflineLimitGB) {
                    ForEach(limits, id: \.self) { Text($0 == 0 ? "Sem limite" : "\($0) GB").tag($0) }
                }
                Toggle("Só no Wi-Fi", isOn: $app.autoOfflineWifiOnly)
            } footer: {
                Text("Quando o limite enche, o app baixa na ordem da lista (curtidas primeiro) e para.")
            }

            Section("Situação") {
                LabeledContent("Faixas automáticas", value: "\(app.autoManaged.filter { app.offlineIds.contains($0) }.count)")
                LabeledContent("Espaço usado", value: ByteCountFormatter.string(fromByteCount: app.autoManagedBytes, countStyle: .file))
                if !app.downloadingIds.isEmpty { LabeledContent("Baixando agora", value: "\(app.downloadingIds.count)") }
                Button("Sincronizar agora") { app.syncAutoOffline() }
            }
        }
        .navigationTitle("Offline automático")
        .navigationBarTitleDisplayMode(.inline)
        .miniPlayerInset()
    }
}
