import SwiftUI
import Network
import Security

struct WG28Node: Codable, Sendable {
    let Name: String
    let Server: String
    let Port: Int
    let Password: String
    let Sni: String
    let Type: String
    let Network: String
    let Skip: Bool
}

@MainActor @Observable final class WG28Proxy {
    static let shared = WG28Proxy()
    private(set) var name = ""
    private(set) var failure = false
    private var session = URLSession(configuration: .ephemeral)
    private let vault = WG28Vault()
    var enabled: Bool { !name.isEmpty }
    init() {
        if let node = vault.read() { apply(node) }
        else if UserDefaults.standard.bool(forKey:"wg28.useProxy") { failure = true }
    }
    func save(_ node: WG28Node?) throws {
        if let node { try vault.write(node) } else { try vault.clear() }
        UserDefaults.standard.set(node != nil,forKey:"wg28.useProxy")
        apply(node)
    }
    private func apply(_ node: WG28Node?) {
        session.invalidateAndCancel()
        let raw = node.flatMap { try? JSONEncoder().encode($0) } ?? Data()
        let port = String(decoding:raw,as:UTF8.self).withCString { wg28Start($0) }
        let config = URLSessionConfiguration.ephemeral
        name = node?.Name ?? ""
        failure = node != nil && port == 0
        if port > 0, let p = NWEndpoint.Port(rawValue:UInt16(port)) {
            let proxy = ProxyConfiguration(httpCONNECTProxy:.hostPort(host:"127.0.0.1",port:p))
            proxy.allowFailover = false
            config.proxyConfigurations = [proxy]
        }
        session = URLSession(configuration:config)
    }
    func data(for request:URLRequest) async throws -> (Data,URLResponse) {
        guard !failure else { throw GlideError("请重新选择应用内代理节点。") }
        return try await session.data(for:request)
    }
    var stats: String {
        guard let s = wg28Stats() else { return "" }
        defer { free(s) }
        return String(cString:s)
    }
    func mediaAnswer(_ sdp:String) throws -> String {
        guard enabled, UserDefaults.standard.bool(forKey:"wg28.udp") else { return sdp }
        wg28Reset()
        let lines = sdp.components(separatedBy:"\n").map { $0.trimmingCharacters(in:.newlines) }
        var user = lines.first(where:{$0.hasPrefix("a=ice-ufrag:")}).map { String($0.dropFirst("a=ice-ufrag:".count)) } ?? ""
        var ports = [String:Int32]()
        var result = [String]()
        for line in lines {
            if line.hasPrefix("a=ice-ufrag:") { user = String(line.dropFirst("a=ice-ufrag:".count)) }
            guard line.hasPrefix("a=candidate:") else { result.append(line); continue }
            var parts = line.components(separatedBy:" ")
            guard parts.count >= 8, parts[2].lowercased()=="udp", let remote = Int32(parts[5]) else { continue }
            let key = "\(parts[4]):\(remote)/\(user)"
            if ports[key] == nil && ports.count < 12 {
                let host = parts[4]
                let port = host.withCString { h in user.withCString { u in wg28UDP(h,remote,u) } }
                if port > 0 { ports[key] = port }
            }
            guard let p = ports[key] else { continue }
            parts[4] = "127.0.0.1"; parts[5] = String(p)
            result.append(parts.joined(separator:" "))
        }
        guard !ports.isEmpty else { throw GlideError("没有可转发的 UDP 候选地址。请关闭「语音转发」再试。") }
        return result.joined(separator:"\r\n")
    }
}

private final class WG28NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse, newRequest request:URLRequest, completionHandler:@escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct WG28Settings: View {
    @State private var input = ""
    @State private var nodes = [WG28Node]()
    @State private var info = ""
    @State private var busy = false
    @AppStorage("wg28.udp") private var udp = false
    private let proxy = WG28Proxy.shared
    var body: some View {
        Form {
            Section {
                LabeledContent("当前节点", value:proxy.failure ? "启动失败" : proxy.enabled ? proxy.name : "未启用")
                if proxy.enabled || proxy.failure {
                    Toggle("语音转发（实验）",isOn:$udp)
                    Button("测试 GPT 连接") { Task { await test() } }.disabled(busy)
                    Text(proxy.stats).font(.caption.monospacedDigit())
                    Button("关闭并清除节点",role:.destructive) {
                        do { try proxy.save(nil); info = "节点已清除"; nodes = []; input = "" }
                        catch { info = "无法清除，请解锁后重试" }
                    }.disabled(busy)
                }
            } header: { Text("WG2.8 · 应用内代理") } footer: {
                Text("手机控制请选择「WG 回环」，开启 WireGuard 的 SideStore 隧道。登录网页由系统浏览器打开，需要时先用 Hiddify 登录。关闭语音转发时，实时媒体使用系统网络。")
            }
            if !info.isEmpty { Section { Text(info).textSelection(.enabled) } }
            Section {
                SecureField("HTTPS 订阅链接或 trojan:// 节点",text:$input)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive()
                Button(busy ? "请稍候…" : "读取节点") { Task { await load() } }.disabled(input.isEmpty || busy)
                ForEach(nodes.indices,id:\.self) { i in
                    Button {
                        do { try proxy.save(nodes[i]); udp = true; awaitTest() }
                        catch { info = "无法保存节点，请解锁手机重试" }
                    } label: { Label(nodes[i].Name,systemImage:"network") }.disabled(busy)
                }
            } header: { Text("导入 Trojan 节点") } footer: {
                Text("支持 Clash YAML 和普通 Trojan TLS 链接，需有效证书。仅向你填写的订阅服务器请求配置，不跟随重定向。只将选中节点保存在本机钥匙串。请使用可信订阅。")
            }
        }.navigationTitle("应用内代理").navigationBarTitleDisplayMode(.inline)
    }
    private func awaitTest() { Task { await test() } }
    private func test() async {
        busy = true; defer { busy = false }
        info = "正在测试 GPT…"
        do {
            let request = URLRequest(url:URL(string:"https://chatgpt.com/backend-api/wham/usage")!,timeoutInterval:15)
            let (_,resp) = try await proxy.data(for:request)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            info = "GPT 返回 HTTP \(code) · \(proxy.stats)\n无登录信息探测，401 表示服务可达。403 不能确认服务可用。此测试不验证语音。"
        } catch { info = "测试失败（\((error as NSError).code)）· \(proxy.stats)\n请尝试其他节点。" }
    }
    private func load() async {
        busy = true; defer { busy = false }
        nodes = []; info = "正在读取…"
        var raw = input.trimmingCharacters(in:.whitespacesAndNewlines)
        input = ""
        if raw.hasPrefix("https://"), let url = URL(string:raw) {
            do {
                var req = URLRequest(url:url,timeoutInterval:20)
                req.setValue("clash.meta/1.19",forHTTPHeaderField:"User-Agent")
                let session = URLSession(configuration:.ephemeral)
                defer { session.invalidateAndCancel() }
                let (bytes,r) = try await session.bytes(for:req,delegate:WG28NoRedirect())
                guard (r as? HTTPURLResponse)?.statusCode == 200 else { info = "订阅未返回 200，请使用直接订阅链接。"; return }
                var d = Data()
                for try await byte in bytes { if d.count >= 2_097_152 { info = "订阅超过 2 MB"; return }; d.append(byte) }
                raw = String(decoding:d,as:UTF8.self)
            } catch { info = "订阅读取失败。可在 Hiddify 联网时先导入。"; return }
        }
        guard raw.utf8.count <= 2_097_152, let s = raw.withCString({ wg28Parse($0) }) else { info = "无法解析"; return }
        defer { free(s) }
        nodes = (try? JSONDecoder().decode([WG28Node].self,from:Data(String(cString:s).utf8))) ?? []
        info = nodes.isEmpty ? "未找到普通 Trojan TLS 节点。可粘贴单条节点链接。" : "找到 \(nodes.count) 个节点，点选后自动测试。"
    }
}


struct WG28Vault {
    private var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:(Bundle.main.bundleIdentifier ?? "Glide") + ".wg28.proxy",
         kSecAttrAccount as String:"session"]
    }
    func read() -> WG28Node? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(WG28Node.self,from:data)
    }
    func write(_ session:WG28Node) throws {
        let attributes:[String:Any] = [kSecValueData as String:try JSONEncoder().encode(session),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes){ _,v in v } as CFDictionary,nil)
        }
        guard status == errSecSuccess else { throw GlideError("请解锁手机以保存登录信息。") }
    }
    func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GlideError("无法移除已保存的登录信息。请解锁 iPhone 后重试。")
        }
    }
}
