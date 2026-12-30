import DeviceHubMedia
import SwiftUI
import DeviceHubClient
import DeviceHubCore
import UIKit

struct PhoneSetup: View {
    @Bindable var model: ProbeModel
    @Environment(\.dismiss) private var dismiss
    @AppStorage("glide.connectedOnce") private var returning = false
    @State private var stage: Stage = .welcome
    @State private var work: Task<Void,Never>?
    @State private var issue = ""
    @State private var openSettings = false
    @State private var retryPair = false
    @State private var tools = false
    @State private var selectedPath = WG2Path.saved
    @State private var wgReport = ""
    @AppStorage("wg26.legacy") private var legacyListener = false
    @State private var copiedLog = false
    @State private var confirmReset = false
    @State private var freshPair = false

    enum Stage {
        case welcome, starting, pair, pairing, choose, finding, ready, failed
        var progress: Int {
            switch self {
            case .welcome, .starting: 1
            case .pair, .pairing: 2
            default: 3
            }
        }
    }

    private var busy: Bool { [.starting,.pairing,.finding].contains(stage) }
    private var title: String {
        switch stage {
        case .welcome: returning ? "重新连接你的 iPhone" : "让 Skydive 控制手机"
        case .starting: "正在设置 Skydive"
        case .pair: "配对这台 iPhone"
        case .pairing: model.pairingCode != nil ? "你的配对码" : "正在准备配对码"
        case .choose: "这是哪台 iPhone？"
        case .finding: "正在检查你的 iPhone"
        case .ready: "一切就绪"
        case .failed: "再试一次"
        }
    }
    private var detail: String {
        switch stage {
        case .welcome: return returning ? "Skydive 将使用已保存的配对。请保持 iPhone 解锁且 Wi-Fi 开启。" : "Skydive 需要本地连接才能看到你的屏幕并替你点按。何时与 OpenAI 共享由你决定。"
        case .starting: return "请允许 iOS 的请求，可能需要输入 iPhone 密码。"
        case .pair: return "你需要快速去一趟「设置」，请先读完步骤，知道该去哪里。"
        case .pairing:
            return model.pairingCode == nil ? "请留在此处，直到六位配对码出现。" : "切换到「设置」前请记住这些数字，且只能在这台 iPhone 上输入。"
        case .choose: return "只选择你手中这台 iPhone。"
        case .finding: return "请保持 Wi-Fi 开启并竖直握持手机，Skydive 正在检查屏幕和触摸控制。"
        case .ready: return "iPhone 已连接。仅当你开始实时会话时，才会与 OpenAI 共享屏幕。"
        case .failed: return issue
        }
    }
    private var symbol: String {
        switch stage {
        case .welcome, .starting: "lock.shield.fill"
        case .pair, .pairing: "gearshape.fill"
        case .ready: "checkmark"
        case .failed: "arrow.clockwise"
        default: "iphone"
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing:20) {
                if stage != .ready && stage != .failed && !returning {
                    HStack(spacing:6) {
                        ForEach(1...3,id:\.self) { i in
                            Capsule().fill(i <= stage.progress ? Color.blue : Color.blue.opacity(0.14)).frame(height:5)
                        }
                    }.frame(width:116).accessibilityLabel("第 \(stage.progress) 步，共 3 步")
                }
                Image(systemName:symbol).font(.system(size:36,weight:.medium))
                    .foregroundStyle(.white).frame(width:86,height:86)
                    .background(LinearGradient(colors:[.cyan,.blue,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing),in:Circle())
                    .shadow(color:.blue.opacity(0.2),radius:14,y:7).accessibilityHidden(true)
                VStack(spacing:10) {
                    Text(title).font(.title.bold()).tracking(-0.6).accessibilityAddTraits(.isHeader)
                    Text(detail).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }.multilineTextAlignment(.center)
                if busy && !(stage == .pairing && model.pairingCode != nil) { ProgressView().accessibilityLabel(title) }
                if stage == .welcome || stage == .failed || stage == .pair {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("手机控制路径").font(.headline)
                        Picker("手机控制路径", selection: $selectedPath) {
                            ForEach(WG2Path.allCases) { path in
                                Text(path.title).tag(path)
                            }
                        }.pickerStyle(.menu).labelsHidden().tint(.blue)
                        Text(selectedPath.hint).font(.footnote).foregroundStyle(.secondary)
                        Divider()
                        Text("配对监听").font(.headline)
                        Picker("配对监听", selection: $legacyListener) {
                            Text("原生监听").tag(false)
                            Text("原监听").tag(true)
                        }.pickerStyle(.segmented)
                        Text(legacyListener ? "使用 WG2.5 的监听方式，设备名含 R。" : "使用 iOS 原生监听，设备名含 N。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.card()
                }
                if !wgReport.isEmpty && (stage == .failed || stage == .ready) {
                    Text(wgReport).font(.footnote).textSelection(.enabled).card()
                    Button("复制连接报告", systemImage:"doc.on.doc") {
                        UIPasteboard.general.setItems([["public.utf8-plain-text":"WG2.8 · iOS " + UIDevice.current.systemVersion + "\n" + wgReport]],
                            options:[.localOnly:true, .expirationDate:Date().addingTimeInterval(600)])
                    }.buttonStyle(.bordered)
                }
                if stage == .failed && !model.pairingHistory.isEmpty { logControls }
                instructions
                if !busy && !model.hasSession && !model.closing && !model.resettingPairing {
                    Button("重置 WG2 配对", role: .destructive) { confirmReset = true }
                        .buttonStyle(.bordered)
                    Text("在系统里删除过配对设备，且重新配对一直转圈时使用。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.padding(.horizontal,24).padding(.vertical,20).frame(maxWidth:.infinity)
        }
        .background(LinearGradient(colors:[Color(red:0.9,green:0.95,blue:1),.white],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
        .safeAreaInset(edge:.bottom) {
            if !busy && stage != .choose {
                VStack(spacing:12) { buttons }.frame(maxWidth:.infinity)
                    .padding(.horizontal,24).padding(.vertical,12)
            }
        }
        .navigationTitle("手机设置 · WG2.8").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.cancellationAction) {
                Button(busy || stage == .choose ? "取消" : "关闭") {
                    if busy || stage == .choose { disconnect() }
                    dismiss()
                }
            }
            if !busy && (model.hasSession || !model.devices.isEmpty || model.localConnection.status == .connected) {
                ToolbarItem(placement:.primaryAction) {
                    Menu {
                        if model.hasSession || model.agentRun != nil {
                            Button("其他控制",systemImage:"slider.horizontal.3") { tools = true }
                        }
                        if model.hasSession || model.localConnection.status == .connected {
                            Button("断开连接",systemImage:"power",role:.destructive) { disconnect() }
                        }
                        if !model.devices.isEmpty {
                            Button("重新配对",systemImage:"arrow.clockwise") { begin(forcePair:true) }
                        }
                    } label: { Image(systemName:"ellipsis.circle") }.accessibilityLabel("更多选项")
                }
            }
        }
        .interactiveDismissDisabled(busy)
        .alert("重置 WG2 的本机配对？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("清除并重新配对", role: .destructive) { resetAndPair() }
        } message: {
            Text("这会永久清除本应用的所有 WG2 配对记录和旧配对身份，立即生成新身份。不会清除 WG1、GPT 登录或系统设置。请先打开开发者模式页面备用。")
        }
        .onAppear {
            if model.phoneReady { stage = .ready }
            else if model.localConnection.status == .connected && model.initialized && !model.hasSession {
                if model.devices.isEmpty { stage = .pair }
                else if model.devices.count > 1 || (UserDefaults.standard.string(forKey:"glide.lastPhone").map { saved in
                    !model.devices.contains { $0.id.rawValue == saved }
                } ?? false) { stage = .choose }
            }
            else if model.agentRun != nil { tools = true }
        }
        .onChange(of:model.phoneReady) { _, ready in
            if stage == .ready && !ready && !tools { stage = .welcome }
        }
        .sheet(isPresented:$tools,onDismiss:{ stage = model.phoneReady ? .ready : .welcome }) {
            NavigationStack {
                ScrollView { GlidePanel(model:model).padding() }
                    .navigationTitle("其他控制").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { tools = false } }
            }
        }
    }

    private var logControls: some View {
        VStack(spacing: 10) {
            Button(copiedLog ? "已复制，点此更新报告" : "复制诊断报告", systemImage:"doc.on.doc") {
                model.updatePairLink()
                UIPasteboard.general.setItems([["public.utf8-plain-text": model.pairingLog]],
                    options:[.localOnly:true, .expirationDate:Date().addingTimeInterval(600)])
                copiedLog = true
            }.buttonStyle(.bordered)
            DisclosureGroup("实时配对日志") {
                Text(model.pairingLog).font(.caption.monospaced())
                    .frame(maxWidth:.infinity, alignment:.leading).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var instructions: some View {
        switch stage {
        case .welcome, .starting:
            VStack(spacing:18) {
                item("network","本地网络","点「允许」，让 Skydive 能找到这台 iPhone。")
                item("lock.shield","独立配对","配对码上方会显示本次设备名。WG1 的配对无需删除。")
            }.card()
        case .pair, .pairing:
            if let code = model.pairingCode, stage == .pairing {
                if freshPair {
                    Text(model.resetStatus).font(.footnote).foregroundStyle(.secondary)
                }
                Text(model.pairHost).font(.headline.monospaced())
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let left = max(0, 120 - Int(context.date.timeIntervalSince(model.pairStarted)))
                    Text("请切换到设置 · 应用超时还剩 \(left) 秒")
                        .font(.caption).monospacedDigit()
                }
                Text(code).font(.system(size:40,weight:.bold,design:.monospaced))
                    .tracking(4).minimumScaleFactor(0.65).lineLimit(1)
                    .foregroundStyle(.blue).privacySensitive().card()
                Text(model.pairReport).font(.footnote).textSelection(.enabled)
                    .frame(maxWidth:.infinity,alignment:.leading).card()
                logControls
            }
            VStack(spacing:18) {
                item("1.circle.fill","打开「设置」","前往「隐私与安全性」→「开发者模式」。")
                item("2.circle.fill","选择「\(model.pairHost)」","如有提示，请先输入 iPhone 密码。")
                item("3.circle.fill","输入 Skydive 的六位配对码","配对后返回 Skydive。若忘记配对码，切换回来重新查看。")
            }.card()
            if stage == .pairing && model.pairingCode != nil {
                Button("重新开始配对") {
                    work?.cancel()
                    stage = .starting
                    work = Task {
                        await model.stop()
                        guard !Task.isCancelled else { return }
                        pair()
                    }
                }.buttonStyle(.bordered)
            }
        case .choose:
            ForEach(model.devices) { device in
                Button(device.name) { work = Task { await find(device) } }.buttonStyle(.bordered)
            }
        case .ready:
            VStack(spacing:16) {
                item("checkmark.circle.fill","屏幕已连接","Skydive 可在本地看到这台 iPhone。")
                item("hand.tap.fill","触摸控制就绪","实时会话期间返回 Skydive 即可停止。")
            }.card()
        default: EmptyView()
        }
    }

    private func item(_ icon:String,_ name:String,_ body:String) -> some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:icon).font(.title3).foregroundStyle(.blue).frame(width:26)
            VStack(alignment:.leading,spacing:4) {
                Text(name).font(.headline)
                Text(body).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    @ViewBuilder private var buttons: some View {
        switch stage {
        case .welcome: primary(returning ? "重新连接" : "继续") { begin() }
        case .pair: primary("开始配对") {
            if selectedPath == model.localConnection.path { pair() }
            else { begin(forcePair:true) }
        }
        case .ready: primary("完成") { dismiss() }
        case .failed:
            if openSettings { Button("打开 Skydive 设置") { UIApplication.shared.open(URL(string:UIApplication.openSettingsURLString)!) } }
            primary(retryPair && selectedPath == model.localConnection.path ? "重新配对" : "重试") {
                begin(forcePair:retryPair && selectedPath == model.localConnection.path)
            }
        default: EmptyView()
        }
    }

    private func primary(_ text:String, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            Text(text).font(.headline).frame(maxWidth:.infinity,minHeight:56)
                .foregroundStyle(.white).background(Color(red:0.14,green:0.35,blue:0.88),in:RoundedRectangle(cornerRadius:20))
        }.disabled(model.closing)
    }

    private func disconnect() {
        work?.cancel()
        model.localConnection.disconnect()
        stage = .welcome
        work = Task { await model.stop() }
    }

    private func resetAndPair() {
        work?.cancel()
        UserDefaults.standard.set(selectedPath.rawValue, forKey: WG2Path.key)
        stage = .starting
        wgReport = ""
        freshPair = false
        work = Task {
            let ready = await model.resetLocalPairing()
            guard !Task.isCancelled else { return }
            guard ready else { fail(model.resetStatus); return }
            returning = false
            freshPair = true
            pair()
        }
    }

    private func begin(forcePair:Bool = false) {
        freshPair = false
        UserDefaults.standard.set(selectedPath.rawValue, forKey: WG2Path.key)
        wgReport = ""
        stage = .starting
        openSettings = false
        retryPair = false
        work = Task {
            if model.hasSession || model.agentRun != nil || model.initialized { await model.stop() }
            guard !Task.isCancelled else { return }
            do { try await model.localConnection.connect(peer:model.vpnPeer) }
            catch ExternalLoopbackConnection.Failure.listener {
                if !Task.isCancelled { fail("无法启动本机回环服务，请关闭占用 UDP 51820 的其他应用后重试。") }
                return
            }
            catch {
                if !Task.isCancelled { fail("未检测到 10.7.0.1 的隧道路由，请开启 WireGuard 的 SideStore 隧道。") }
                return
            }
            guard !Task.isCancelled else { return }
            await model.prepare()
            guard !Task.isCancelled else { return }
            guard model.initialized else { fail("请开启 Wi-Fi，并在 Skydive 设置中允许本地网络。",settings:true); return }
            model.startDiscovery()
            if forcePair || model.devices.isEmpty { stage = .pair }
            else if model.devices.count == 1 { await find(model.devices[0]) }
            else { stage = .choose }
        }
    }

    private func pair() {
        stage = .pairing
        copiedLog = false
        wgReport = ""
        guard model.canStart else { fail("请稍等片刻后重试。",pair:true); return }
        work = Task {
            await model.startPairing()
            guard !Task.isCancelled else { return }
            guard model.pairing || model.pairedNow else { fail("配对服务未启动，请重试。",pair:true); return }
            let start = model.pairStarted
            while model.pairing {
                model.updatePairLink()
                let limit: TimeInterval = model.pairCodeIssued ? 120 : 20
                if Date().timeIntervalSince(start) > limit && !model.pairedNow {
                    await model.stop()
                    guard !Task.isCancelled else { return }
                    wgReport = model.pairReport
                    fail("应用等待超时。请查看下方配对进度。",pair:true)
                    return
                }
                do { try await Task.sleep(for:.milliseconds(250)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            guard model.pairedNow, let selected = model.justPairedDevice else {
                wgReport = model.pairReport
                let reason = model.pairExpired ? "后台时间已到或任务被取消" : "配对中断"
                fail("\(reason) · \(model.pairStage)。请提前打开开发者模式页面，重新开始后只选新配对码上方的设备名。",pair:true)
                return
            }
            // During recovery, start the control tunnel only after native pairing succeeds.
            if freshPair {
                stage = .finding
                while model.backgrounded {
                    do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                do { try await model.localConnection.connect(peer: model.vpnPeer) }
                catch {
                    if !Task.isCancelled {
                        fail("配对已保存。请检查控制路径和 WireGuard 隧道后点重试，无需重置。")
                    }
                    return
                }
                guard !Task.isCancelled else { return }
                freshPair = false
            }
            model.startDiscovery()
            await find(selected)
        }
    }

    private func find(_ selected: DeviceSummary) async {
        stage = .finding
        while model.backgrounded {
            do { try await Task.sleep(for:.milliseconds(200)) } catch { return }
        }
        do {
            try await model.waitForPhone(selected)
            wgReport = "\(model.localConnection.path.title) · 已验证屏幕和触控\n\(model.localConnection.checkResult)\n\(model.wgFrameStats)"
            await model.refreshRouteDiagnostics()
            appendLocalRouteReport()
            returning = true
            stage = .ready
            return
        } catch {
            guard !Task.isCancelled else { return }
        }
        let detail: String
        if model.hasSession { detail = "会话已建立，但屏幕或触控尚未就绪。请竖屏解锁。" }
        else if !model.devices.contains(where: { $0.id == selected.id && $0.reachability == .reachable }) {
            detail = "已配对的手机尚不可达。请检查 Wi-Fi 和本地网络权限。"
        } else { detail = "已发现手机，但未建立控制会话。" }
        await model.refreshRouteDiagnostics()
        let counts = await model.localConnection.summary()
        let event = model.routeSnapshot.events.last
        let phase = [event?.operation, event?.outcome, event?.stage, event?.code].compactMap { $0 }.joined(separator: " · ")
        wgReport = [model.localConnection.path.title, model.localConnection.checkResult, counts, phase, model.wgFrameStats].filter { !$0.isEmpty }.joined(separator:"\n")
        appendLocalRouteReport()
        if model.hasSession || model.connecting { await model.stop() }
        guard !Task.isCancelled else { return }
        if model.localConnection.path == .hiddify && !model.hasSession && model.routeSnapshot.verificationSuccesses == 0 {
            fail("本机直连尚未通过验证。请保留配对，复制连接报告，或切换到 WG 回环后重试。")
            return
        }
        explain(detail,settings:true)
    }

    private func appendLocalRouteReport() {
        guard model.localConnection.path == .hiddify else { return }
        let snapshot = model.routeSnapshot
        wgReport += "\n验证成功 \(snapshot.verificationSuccesses) / \(snapshot.verificationAttempts)"
        if snapshot.events.isEmpty { wgReport += "\n未进入端口验证，请检查 Wi-Fi 和本地网络权限。" }
        for e in snapshot.events.suffix(16) {
            wgReport += "\n" + [e.operation, e.outcome, e.stage, e.code].compactMap { $0 }.joined(separator:" · ")
        }
    }

    private func fail(_ text:String,settings:Bool = false,pair:Bool = false) {
        issue = text; openSettings = settings; retryPair = pair; stage = .failed
    }

    private func explain(_ fallback:String,settings:Bool = false,pair:Bool = false) {
        switch model.lastFailure {
        case .localNetworkDenied: fail("请为 Skydive 开启本地网络权限，返回后重试。",settings:true)
        case .developerModeDisabled: fail("打开「设置」→「隐私与安全性」→「开发者模式」，将其开启并按重启提示操作。")
        case .deviceLocked: fail("请解锁这台 iPhone 后重试。")
        case .deviceBusy: fail("请先结束其他手机控制会话，再重试。")
        case .developerImageUnavailable: fail("开发者镜像不可用。请先确认手机已挂载镜像，无需删除配对。")
        case .developerImageIncompatible: fail("开发者镜像与当前系统不兼容。请检查镜像版本，无需删除配对。")
        case .needsPairing,.pairingTimedOut,.pairingRejected,.incorrectPairingCode,.corruptPairingRecord,.peerAuthenticationFailed:
            fail("请重新开始配对，在开发者模式中选择 Skydive 并输入最新配对码。",pair:true)
        case .decoderFailed,.mediaStalled: fail("请竖直握持并解锁这台 iPhone 后重试。")
        default: fail(fallback,settings:settings,pair:pair)
        }
    }
}

private extension View {
    func card() -> some View {
        padding(20).frame(maxWidth:.infinity).background(.white,in:RoundedRectangle(cornerRadius:24))
            .shadow(color:.blue.opacity(0.07),radius:16,y:6)
    }
}
