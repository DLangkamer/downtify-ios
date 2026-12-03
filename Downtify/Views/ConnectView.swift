import SwiftUI

struct ConnectView: View {
    @EnvironmentObject var app: AppState

    enum Method: String, CaseIterable { case password = "Usuário e senha", code = "Código de pareamento" }

    @State private var address = ""
    @State private var method = Method.password
    @State private var username = ""
    @State private var password = ""
    @State private var code = ""
    @State private var info: ServerInfo?
    @State private var busy = false
    @State private var error: String?
    @State private var scanning = false
    @StateObject private var discovery = ServerDiscovery()

    var body: some View {
        NavigationStack {
            Form {
                if !discovery.servers.isEmpty {
                    Section("Encontrados na rede") {
                        ForEach(discovery.servers) { s in
                            Button {
                                address = s.address
                                Task { await check() }
                            } label: {
                                HStack { Image(systemName: "server.rack"); VStack(alignment: .leading) { Text(s.name); Text(s.address).font(.caption).foregroundStyle(.secondary) } }
                            }
                        }
                    }
                }

                Section {
                    TextField("meuservidor.com ou 192.168.0.10:8000", text: $address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .onChange(of: address) { _ in info = nil }
                    Button {
                        Task { await check() }
                    } label: {
                        HStack { Text("Verificar servidor"); if busy && info == nil { Spacer(); ProgressView() } }
                    }
                    .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                } header: {
                    Text("Servidor Downtify")
                } footer: {
                    if let info {
                        Label("\(info.name) · v\(info.version)", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.accent)
                    } else {
                        Text("Pode colar também o link de pareamento (downtify://pair?…) no campo de código.")
                    }
                }

                if info != nil {
                    Section("Entrar") {
                        if info?.capabilities.passwordSignIn == true && info?.capabilities.pairing == true {
                            Picker("Método", selection: $method) {
                                ForEach(Method.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }
                        if effectiveMethod == .password {
                            TextField("Usuário", text: $username)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            SecureField("Senha", text: $password)
                        } else {
                            TextField("Código (XXXX-XXXX) ou link downtify://pair", text: $code)
                                .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            Button { scanning = true } label: { Label("Ler QR code de pareamento", systemImage: "qrcode.viewfinder") }
                            Text("No site do Downtify: Configurações → Apps → Pair a phone.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Button {
                            Task { await connect() }
                        } label: {
                            HStack { Text("Conectar").bold(); if busy { Spacer(); ProgressView() } }
                        }
                        .disabled(busy || !canConnect)
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(.red).font(.footnote) }
                }
            }
            .navigationTitle("Downtify")
            .onAppear { discovery.start() }
            .onDisappear { discovery.stop() }
            .sheet(isPresented: $scanning) {
                QRScannerSheet { value in
                    scanning = false
                    handleScanned(value)
                }
            }
        }
    }

    private func handleScanned(_ value: String) {
        code = value
        method = .code
        // Link downtify://pair?url=…&code=… já traz o endereço do servidor.
        if let comps = URLComponents(string: value), let u = comps.queryItems?.first(where: { $0.name == "url" })?.value {
            address = u
        }
    }

    private var effectiveMethod: Method {
        guard let caps = info?.capabilities else { return method }
        if caps.passwordSignIn && !caps.pairing { return .password }
        if !caps.passwordSignIn { return .code }
        return method
    }

    private var canConnect: Bool {
        effectiveMethod == .password ? (!username.isEmpty && !password.isEmpty) : !code.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func check() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let (_, i) = try await app.probe(address: address)
            info = i
            method = i.capabilities.passwordSignIn ? .password : .code
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func connect() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            if effectiveMethod == .password {
                try await app.signIn(address: address, username: username, password: password)
            } else {
                var pairAddress = address
                var pairCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
                // Link do QR code: downtify://pair?url=…&sid=…&code=…
                if pairCode.lowercased().hasPrefix("downtify://"), let comps = URLComponents(string: pairCode) {
                    if let u = comps.queryItems?.first(where: { $0.name == "url" })?.value { pairAddress = u }
                    if let c = comps.queryItems?.first(where: { $0.name == "code" })?.value { pairCode = c }
                }
                try await app.pair(address: pairAddress, code: pairCode)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
