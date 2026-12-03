import Foundation
import UIKit

/// Downloads offline com URLSession em segundo plano: continuam com o app fechado.
final class DownloadService: NSObject, URLSessionDownloadDelegate {
    static let shared = DownloadService()

    var onProgress: ((String, Double) -> Void)?
    var onFinished: ((String, String?) -> Void)?    // (trackId, nomeDoArquivo ou nil se falhou)
    var backgroundCompletion: (() -> Void)?

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.background(withIdentifier: "com.lorena.downtify.downloads")
        cfg.sessionSendsLaunchEvents = true
        cfg.isDiscretionary = false
        cfg.allowsCellularAccess = true
        return URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }()

    static var offlineDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Offline", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Reconecta ao session em segundo plano e devolve ids com download em andamento.
    func restore(_ completion: @escaping ([String]) -> Void) {
        session.getAllTasks { tasks in
            let ids = tasks.compactMap { $0.taskDescription?.components(separatedBy: "|").first }
            DispatchQueue.main.async { completion(ids) }
        }
    }

    func enqueue(id: String, ext: String, request: URLRequest) {
        let task = session.downloadTask(with: request)
        task.taskDescription = "\(id)|\(ext)"
        task.resume()
    }

    func cancelAll() {
        session.getAllTasks { $0.forEach { $0.cancel() } }
    }

    // MARK: URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard totalBytesExpectedToWrite > 0, let id = downloadTask.taskDescription?.components(separatedBy: "|").first else { return }
        let p = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        DispatchQueue.main.async { self.onProgress?(id, p) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let parts = (downloadTask.taskDescription ?? "").components(separatedBy: "|")
        guard parts.count == 2 else { return }
        let id = parts[0], ext = parts[1]
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            DispatchQueue.main.async { self.onFinished?(id, nil) }
            return
        }
        let fileName = "\(id).\(ext)"
        let dest = Self.offlineDir.appendingPathComponent(fileName)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            DispatchQueue.main.async { self.onFinished?(id, fileName) }
        } catch {
            DispatchQueue.main.async { self.onFinished?(id, nil) }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error != nil, let id = task.taskDescription?.components(separatedBy: "|").first else { return }
        DispatchQueue.main.async { self.onFinished?(id, nil) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        DispatchQueue.main.async {
            self.backgroundCompletion?()
            self.backgroundCompletion = nil
        }
    }
}
