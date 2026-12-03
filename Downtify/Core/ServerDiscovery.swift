import Foundation

struct FoundServer: Identifiable, Hashable {
    var id: String { address }
    let name: String
    let address: String
}

/// Procura servidores Downtify na rede local (mDNS `_downtify._tcp`).
final class ServerDiscovery: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    @Published private(set) var servers: [FoundServer] = []
    private let browser = NetServiceBrowser()
    private var pending: [NetService] = []

    func start() {
        servers = []
        browser.delegate = self
        browser.searchForServices(ofType: "_downtify._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        pending.forEach { $0.stop() }
        pending = []
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        pending.append(service)
        service.delegate = self
        service.resolve(withTimeout: 5)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName else { return }
        var h = host
        if h.hasSuffix(".") { h.removeLast() }
        var scheme = "http"
        if let txt = sender.txtRecordData() {
            let dict = NetService.dictionary(fromTXTRecord: txt)
            if let d = dict["tls"] ?? dict["https"], String(data: d, encoding: .utf8) == "1" || String(data: d, encoding: .utf8) == "true" { scheme = "https" }
        }
        let address = "\(scheme)://\(h):\(sender.port)"
        DispatchQueue.main.async {
            if !self.servers.contains(where: { $0.address == address }) {
                self.servers.append(FoundServer(name: sender.name, address: address))
            }
        }
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {}
}
