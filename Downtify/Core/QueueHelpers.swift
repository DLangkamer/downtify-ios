import Foundation

extension AppState {
    var activeJobs: [QueueJob] { queue.filter { $0.status == "downloading" } }
    var waitingJobs: [QueueJob] { queue.filter { !["downloading", "done", "error"].contains($0.status) } }
    var failedJobs: [QueueJob] { queue.filter { $0.status == "error" && !dismissedJobIds.contains($0.id) } }
    var doneJobs: [QueueJob] { queue.filter { $0.status == "done" && !dismissedJobIds.contains($0.id) } }
    var activeJobCount: Int { activeJobs.count + waitingJobs.count }

    var queueSummary: String {
        var parts: [String] = []
        if !activeJobs.isEmpty { parts.append("Baixando \(activeJobs.count)") }
        if !waitingJobs.isEmpty { parts.append("Na fila \(waitingJobs.count)") }
        if !failedJobs.isEmpty { parts.append("\(failedJobs.count) com erro") }
        return parts.isEmpty ? "Nenhum download em andamento" : parts.joined(separator: " · ")
    }
}
