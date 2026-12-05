import Photos
import SwiftUI

/// AI best-shot comparison. Hidden in the phase 1 beta by `Features.ai`; kept for v1.1.
extension LibraryStore {
    private func appendMessage(_ text: String) {
        message = [message, text].compactMap { $0 }.joined(separator: "\n\n")
    }
    /// A scan passes `keepingMessage` so its skipped-photos notice is not lost to AI progress.
    func analyze(backend: String, keepingMessage: Bool = false) {
        guard !analyzing, !deleting, let url = URL(string: backend), let host = url.host,
            url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
        else {
            if !keepingMessage { message = nil }
            appendMessage("Set an HTTPS AI server in Settings. The simulator can use http://localhost:5173.")
            return
        }
        let run = generation
        let taskID = UUID()
        analysisRun = taskID
        analyzing = true
        failureCount = 0
        if !keepingMessage { message = nil }
        analysisTask = Task {
            defer {
                if generation == run && analysisRun == taskID {
                    analyzing = false
                    activity = nil
                }
            }
            var lastFailure: String?
            for id in pendingGroups.filter({ !$0.isDemo && $0.shots.count > 1 && $0.ai == nil }).map(\.id) {
                if Task.isCancelled || generation != run || analysisRun != taskID { return }
                guard let group = groups.first(where: { $0.id == id && !$0.reviewed }) else { continue }
                activity = "AI is comparing \(group.title)"
                do {
                    let result = try await AIClient(baseURL: url, session: session).compare(group.shots) {
                        [previews] shot in
                        try previews.data(for: shot)
                    }
                    try Task.checkCancellation()
                    guard generation == run, analysisRun == taskID,
                        let index = groups.firstIndex(where: { $0.id == id && !$0.reviewed })
                    else { continue }
                    groups[index].bestID = result.bestShotId
                    groups[index].ai = result
                    if !groups[index].manuallyEdited { groups[index].kept = [result.bestShotId] }
                    save()
                } catch is CancellationError { return } catch {
                    if Task.isCancelled { return }
                    failureCount += 1
                    if (error as? AIRequestFailure)?.stopsQueue == true {
                        appendMessage(error.localizedDescription)
                        return
                    }
                    lastFailure = error.localizedDescription
                }
            }
            if let lastFailure {
                appendMessage(
                    "AI could not compare \(failureCount) of the groups. Successful AI picks have been saved.\n\n"
                        + lastFailure)
            }
        }
    }
}
