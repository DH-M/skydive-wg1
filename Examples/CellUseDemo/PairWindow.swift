@preconcurrency import BackgroundTasks
import Foundation
import Observation

/// Optional, user-initiated continuation. Pairing also works with a short UIKit lease.
@MainActor @Observable
final class PairWindow {
    private(set) var running = false
    @ObservationIgnored private var identifier: String?
    @ObservationIgnored private var job: BGContinuedProcessingTask?
    private var step: Int64 = 0

    func start(expired: @escaping @MainActor () -> Void) {
        finish(false)
        step = 0
        guard let bundle = Bundle.main.bundleIdentifier else { return }
        let id = bundle + ".probe.pair." + UUID().uuidString
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        guard allowed.contains(where: { $0.hasSuffix(".*") && id.hasPrefix(String($0.dropLast())) }) else { return }
        identifier = id
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, self.identifier == id, let work = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.job = work
                self.running = true
                work.progress.totalUnitCount = 4
                work.progress.completedUnitCount = self.step
                work.expirationHandler = { [weak self] in
                    Task { @MainActor in
                        guard let self, self.identifier == id else { return }
                        self.finish(false)
                        expired()
                    }
                }
            }
        }
        guard registered else { identifier = nil; return }
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Skydive WG2.1", subtitle: "正在配对这台 iPhone")
        request.strategy = .fail
        Task { [weak self] in
            guard self?.identifier == id else { return }
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
                if self?.identifier != id { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
            } catch {
                if self?.identifier == id { self?.finish(false) }
            }
        }
    }

    func advance(_ value: Int64) {
        step = max(step, value)
        job?.progress.completedUnitCount = step
    }

    func finish(_ success: Bool) {
        let id = identifier
        identifier = nil
        running = false
        if let job {
            job.expirationHandler = nil
            if success { job.progress.completedUnitCount = 4 }
            job.setTaskCompleted(success: success)
        } else if let id { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
        job = nil
    }
}
