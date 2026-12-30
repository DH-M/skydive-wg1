import Foundation
import Darwin
import PhoneProbeCore

enum WG2Path: String, CaseIterable, Identifiable, Sendable {
    case hiddify, direct, wireGuard, advertised
    var id: String { rawValue }
    static let key = "wg2.selectedPath"
    static var saved: Self {
        Self(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .direct
    }
    var mode: ConnectionRoute.Mode {
        switch self {
        case .hiddify: .wifiLocal
        case .direct: .direct
        case .wireGuard: .localVPN
        case .advertised: .vpnAdvertisedPort
        }
    }
    var title: String {
        switch self {
        case .hiddify: "Hiddify 实验"
        case .direct: "Wi-Fi 直连"
        case .wireGuard: "WG 回环"
        case .advertised: "WG 动态端口"
        }
    }
    var hint: String {
        switch self {
        case .hiddify: "只开 Hiddify，保持 Wi-Fi 连接。通过本机 Wi-Fi 地址验证已配对设备，依次测试固定端口和公布端口，无需重置配对。"
        case .direct: "保持 Wi-Fi 连接，可只开 Hiddify。使用配对设备公布的地址，不启动 WireGuard。iOS 可能不允许本机直连。"
        case .wireGuard: "开启 WireGuard 的 SideStore 隧道，使用 WG1 的固定端口。请先退出 WG1，避免占用本机回环端口。"
        case .advertised: "开启 WireGuard 的 SideStore 隧道，使用设备公布的端口。固定端口连接失败时可试。"
        }
    }
}

// Prove local delivery with a fresh, opaque token. Never send device or pairing data.
// There is no echo service: a short-lived receiver accepts only this attempt's nonce.
enum WG2LoopTest {
    static func check() async throws -> Bool {
        let rx = socket(AF_INET, SOCK_DGRAM, 0)
        guard rx >= 0 else { return false }
        defer { Darwin.close(rx) }
        let tx = socket(AF_INET, SOCK_DGRAM, 0)
        guard tx >= 0 else { return false }
        defer { Darwin.close(tx) }
        var addr = sockaddr_in()
        let n = socklen_t(MemoryLayout<sockaddr_in>.size)
        addr.sin_len = UInt8(n)
        addr.sin_family = sa_family_t(AF_INET)
        var length = n
        let bound = withUnsafeMutablePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(rx, sa, n) == 0 && getsockname(rx, sa, &length) == 0
            }
        }
        guard bound else { return false }
        addr.sin_addr.s_addr = inet_addr("10.7.0.1")
        let ok = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(tx, $0, n) == 0 }
        }
        guard ok else { return false }
        let token = Array(UUID().uuidString.utf8)
        var bytes = [UInt8](repeating: 0, count: token.count + 1)
        for i in 0..<40 {
            try Task.checkCancellation()
            if i % 10 == 0 {
                _ = token.withUnsafeBytes { Darwin.send(tx, $0.baseAddress!, $0.count, 0) }
            }
            try await Task.sleep(for: .milliseconds(75))
            let size = bytes.withUnsafeMutableBytes { Darwin.recv(rx, $0.baseAddress!, $0.count, MSG_DONTWAIT) }
            if size == token.count && bytes.prefix(size).elementsEqual(token) { return true }
        }
        return false
    }
}
