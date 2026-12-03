import Foundation

/// WebSocket em tempo real (/api/ws): progresso de downloads, library_changed, playlists_changed etc.
/// Reconecta sozinho com espera crescente, a menos que tenha sido desligado de propósito.
final class SocketClient {
    var onMessage: ((Data) -> Void)?
    var onUnauthorized: (() -> Void)?

    private var task: URLSessionWebSocketTask?
    private let session = URLSession(configuration: .default)
    private var generation = 0
    private var request: URLRequest?
    private var failures = 0
    private let lock = NSLock()

    var isConnected: Bool { lock.lock(); defer { lock.unlock() }; return task != nil }

    func connect(url: URL, headers: [String: String]) {
        var req = URLRequest(url: url)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        lock.lock()
        generation += 1
        let gen = generation
        task?.cancel(with: .goingAway, reason: nil)
        request = req
        failures = 0
        lock.unlock()
        open(generation: gen)
    }

    func disconnect() {
        lock.lock()
        generation += 1
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        request = nil
        lock.unlock()
    }

    private func open(generation gen: Int) {
        lock.lock()
        guard gen == generation, let req = request else { lock.unlock(); return }
        let t = session.webSocketTask(with: req)
        task = t
        lock.unlock()
        t.resume()
        receive(t, generation: gen)
    }

    private func receive(_ t: URLSessionWebSocketTask, generation gen: Int) {
        t.receive { [weak self] result in
            guard let self else { return }
            self.lock.lock()
            let current = (gen == self.generation)
            self.lock.unlock()
            guard current else { return }

            switch result {
            case .success(let message):
                self.lock.lock(); self.failures = 0; self.lock.unlock()
                switch message {
                case .string(let s): self.onMessage?(Data(s.utf8))
                case .data(let d): self.onMessage?(d)
                @unknown default: break
                }
                self.receive(t, generation: gen)
            case .failure:
                if t.closeCode.rawValue == 4401 {
                    self.disconnect()
                    self.onUnauthorized?()
                    return
                }
                self.lock.lock()
                self.failures += 1
                self.task = nil
                let delay = min(30.0, Double(self.failures) * 3.0)
                self.lock.unlock()
                DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.open(generation: gen)
                }
            }
        }
    }
}
