@preconcurrency import BackgroundTasks
import Foundation
import Observation

/// Optional, user-initiated continuation. Pairing also works with a short UIKit lease.
@MainActor @Observable
final class PairWindow {
    private(set) var status = "未申请"
    private(set) var running = false
    @ObservationIgnored private var identifier: String?
    @ObservationIgnored private var job: BGContinuedProcessingTask?
    private var step: Int64 = 0

    func start(expired: @escaping @MainActor () -> Void) {
        finish(false)
        step = 0
        status = "缺少应用标识"
        guard let bundle = Bundle.main.bundleIdentifier else { return }
        let id = bundle + ".probe.pair." + UUID().uuidString
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        guard allowed.contains(where: { $0.hasSuffix(".*") && id.hasPrefix(String($0.dropLast())) }) else { status = "签名后标识与后台配置不匹配"; return }
        status = "正在注册"
        identifier = id
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self, self.identifier == id, let work = task as? BGContinuedProcessingTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.job = work
                self.running = true
                self.status = "后台任务已启动"
                work.progress.totalUnitCount = 4
                work.progress.completedUnitCount = self.step
                work.expirationHandler = { [weak self] in
                    Task { @MainActor in
                        guard let self, self.identifier == id else { return }
                        self.status = "系统结束了持续任务"
                        self.finish(false)
                        expired()
                    }
                }
            }
        }
        guard registered else { identifier = nil; status = "注册被拒绝"; return }
        status = "正在申请"
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Skydive WG2.3", subtitle: "正在配对这台 iPhone")
        request.strategy = .fail
        Task { [weak self] in
            guard self?.identifier == id else { return }
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
                if self?.identifier != id { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
                else if self?.running == false { self?.status = "已提交，等待系统启动" }
            } catch {
                if self?.identifier == id {
                    let e = error as NSError
                    let reason: String
                    switch (e.domain, e.code) {
                    case ("BGTaskSchedulerErrorDomain", 1): reason = "系统暂不可用"
                    case ("BGTaskSchedulerErrorDomain", 2): reason = "待处理任务过多"
                    case ("BGTaskSchedulerErrorDomain", 3): reason = "系统不允许"
                    case ("BGTaskSchedulerErrorDomain", 4): reason = "无法立即启动"
                    default: reason = "提交失败"
                    }
                    self?.status = "\(reason)（\(e.code)）"
                    self?.finish(false)
                }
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
