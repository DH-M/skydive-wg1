import Foundation
import Darwin
import DeviceHubTransport

/// Only local Wi-Fi interface addresses are eligible. No proxy credentials or remote hosts.
enum LocalWiFi {
    struct Candidate: Sendable {
        let label: String
        let endpoint: NativeResolvedEndpoint
    }

    static func endpoints(port: UInt16) -> [Candidate] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(first) }
        var v4: Data?
        var v6: Data?
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor {
            let row = item.pointee
            cursor = row.ifa_next
            guard row.ifa_flags & UInt32(IFF_UP) != 0,
                  String(cString: row.ifa_name) == "en0", let address = row.ifa_addr else { continue }
            switch Int32(address.pointee.sa_family) {
            case AF_INET:
                var raw = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
                v4 = withUnsafeBytes(of: &raw) { Data($0) }
            case AF_INET6:
                var raw = UnsafeRawPointer(address).assumingMemoryBound(to: sockaddr_in6.self).pointee.sin6_addr
                var bytes = withUnsafeBytes(of: &raw) { Data($0) }
                if bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80 {
                    // Darwin may store the scope in the address. Pass it separately.
                    bytes[2] = 0
                    bytes[3] = 0
                    v6 = bytes
                }
            default: break
            }
        }
        var choices: [Candidate] = []
        for p in LocalPortPlan.ports(port) {
            let suffix = p == 49152 ? "固定" : "公布"
            if let v4, let ep = try? NativeResolvedEndpoint(family: .ipv4, address: v4, scopeID: 0, port: p) {
                choices.append(Candidate(label: "IPv4 " + suffix, endpoint: ep))
            }
            if let v6, let ep = try? NativeResolvedEndpoint(family: .ipv6, address: v6, scopeID: if_nametoindex("en0"), port: p) {
                choices.append(Candidate(label: "IPv6 " + suffix, endpoint: ep))
            }
        }
        return choices
    }

    static func route(_ original: NativeRemoteSessionRequest, via endpoint: NativeResolvedEndpoint)
        throws(NativeSessionFailure) -> NativeRemoteSessionRequest {
        do {
            let service = try NativeRemoteService(endpoint: endpoint,
                identifier: original.service.identifier, authTags: original.service.authTags)
            return NativeRemoteSessionRequest(generation: original.generation,
                controller: original.controller, target: original.target, service: service)
        } catch {
            throw NativeSessionFailure(code: "invalid_argument", stage: "native_boundary", retryable: false)
        }
    }

    static func verify(_ original: NativeRemoteSessionRequest, using native: NativeSessionClient,
                       diagnostics: RouteDiagnostics) async throws(NativeSessionFailure) {
        let id = original.service.identifier
        await diagnostics.remember(nil, for: id)
        let port = original.service.endpoint.port
        let list = endpoints(port: port)
        for item in list {
            guard !Task.isCancelled, endpoints(port: port).contains(where: { $0.endpoint == item.endpoint }) else { break }
            let request = try route(original, via: item.endpoint)
            await diagnostics.record(item.label, "尝试")
            await diagnostics.record("verify", "started")
            do throws(NativeSessionFailure) {
                try await native.verifyRemotePairing(request)
                await diagnostics.remember(item.endpoint, for: id)
                await diagnostics.record("verify", "succeeded")
                await diagnostics.record(item.label, "验证通过")
                return
            } catch {
                await diagnostics.record("verify", "failed", failure: error)
                guard LocalPortPlan.retry(code: error.code, stage: error.stage, retryable: error.retryable),
                      item.endpoint != list.last?.endpoint else { throw error }
            }
        }
        let failure = NativeSessionFailure(code: "invalid_argument", stage: "native_boundary", retryable: true)
        await diagnostics.record("本机 Wi-Fi", list.isEmpty ? "未找到本机地址" : "连接取消或地址变化", failure: failure)
        throw failure
    }
}
