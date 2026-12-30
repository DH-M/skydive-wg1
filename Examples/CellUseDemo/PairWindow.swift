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

    static let shared = PairWindow()
    private(set) var registration = "尚未注册"
    @ObservationIgnored private var registeredID: String?
    @ObservationIgnored private var run: UUID?
    @ObservationIgnored private var onExpire: (@MainActor () -> Void)?

    func prepare() {
        guard registeredID == nil, let bundle = Bundle.main.bundleIdentifier else { return }
        let allowed = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        guard let declared = allowed.first(where: { $0.hasSuffix(".pair25") }) else {
            registration = "缺少固定任务声明"
            return
        }
        let changed = declared != bundle + ".pair25"
        let prefix = changed ? "签名标识有变化" : "签名标识匹配"
        let signed = bundle + ".pair25"
        var candidates = [declared]
        if changed && allowed.contains(where: { $0.hasSuffix(".*") && signed.hasPrefix(String($0.dropLast())) }) {
            candidates.insert(signed, at: 0)
        }
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String] ?? []
        let check = modes.contains("processing") ? " · 已声明处理模式" : " · 缺少处理模式"
        for id in candidates {
            let accepted = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { [weak self] task in
                MainActor.assumeIsolated {
                    guard let self, self.identifier == id, let token = self.run, self.job == nil,
                          let work = task as? BGContinuedProcessingTask else {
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
                            guard let self, self.run == token else { return }
                            self.status = "系统结束了持续任务"
                            let callback = self.onExpire
                            self.finish(false)
                            callback?()
                        }
                    }
                }
            }
            if accepted {
                registeredID = id
                registration = prefix + (id == signed ? " · 签名标识注册成功" : " · 原声明注册成功") + check
                return
            }
        }
        registration = prefix + (candidates.count == 2 ? " · 两次注册均被拒绝" : " · 固定注册被拒绝") + check
    }

    func start(expired: @escaping @MainActor () -> Void) {
        finish(false)
        step = 0
        guard let id = registeredID else { status = "仅使用短时许可"; return }
        let token = UUID()
        run = token
        onExpire = expired
        identifier = id
        status = "正在申请"
        let request = BGContinuedProcessingTaskRequest(identifier: id, title: "Skydive WG2.5", subtitle: "正在配对这台 iPhone")
        request.strategy = .fail
        Task { [weak self] in
            guard self?.run == token else { return }
            do {
                try await BGTaskScheduler.shared.submitTaskRequest(request)
                if self?.run != token { if self?.run == nil { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) } }
                else if self?.running == false { self?.status = "已提交，等待系统启动" }
            } catch {
                if self?.run == token {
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
        run = nil
        onExpire = nil
        running = false
        if let job {
            job.expirationHandler = nil
            if success { job.progress.completedUnitCount = 4 }
            job.setTaskCompleted(success: success)
        } else if let id { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
        job = nil
    }
}
