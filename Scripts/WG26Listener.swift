@preconcurrency import Network
import Foundation

// All mutable listener and connection state is confined to queue.
final class WG26Listener: @unchecked Sendable {
    private let queue = DispatchQueue(label: "wg26.pair.listener")
    private var listener: NWListener?
    private var pending: CheckedContinuation<UInt16, Error>?
    private var sockets: [UUID: [NWConnection]] = [:]
    private var stopped = false
    private var started = ProcessInfo.processInfo.systemUptime
    private var log: [String] = []
    private let attempt: String

    init(attempt: String) { self.attempt = attempt }

    private func event(_ value: String) {
        let t = Int((ProcessInfo.processInfo.systemUptime - started) * 1000)
        log.append("+\(t) ms  \(value)")
        if log.count > 24 { log.removeFirst() }
        if UserDefaults.standard.string(forKey: "wg26.attempt") == attempt {
            UserDefaults.standard.set(log, forKey: "wg26.events")
        }
    }

    func open(target: UInt16) async throws -> UInt16 {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard !stopped, let destination = NWEndpoint.Port(rawValue: target), target != 0 else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                pending = continuation
                do {
                    let options = NWParameters.tcp
                    options.includePeerToPeer = true
                    let server = try NWListener(using: options, on: .any)
                    listener = server
                    server.newConnectionHandler = { [weak self] socket in
                        guard let self, !self.stopped else { socket.cancel(); return }
                        self.accept(socket, destination)
                    }
                    server.stateUpdateHandler = { [weak self] state in
                        guard let self, !self.stopped else { return }
                        switch state {
                        case .ready:
                            guard let port = self.listener?.port?.rawValue, port != 0 else {
                                self.fail(); return
                            }
                            self.event("原生监听就绪")
                            self.pending?.resume(returning: port)
                            self.pending = nil
                        case .waiting: self.event("等待网络")
                        case .failed, .cancelled: self.fail()
                        default: break
                        }
                    }
                    server.start(queue: queue)
                    queue.asyncAfter(deadline: .now() + 5) { [weak self] in
                        if self?.pending != nil { self?.fail() }
                    }
                } catch { fail() }
            }
        }
    }

    private func fail() {
        event("原生监听启动失败或已中断")
        shutdown()
    }

    private func accept(_ peer: NWConnection, _ port: NWEndpoint.Port) {
        guard sockets.count < 4 else { peer.cancel(); return }
        let id = UUID()
        sockets[id] = [peer]
        event("收到原生 TCP 连接")
        peer.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.close(id) }
        }
        peer.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 8) { [weak self] in
            if self?.sockets[id]?.count == 1 { self?.close(id) }
        }
        peer.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] bytes, _, _, error in
            guard let self, self.sockets[id] != nil else { return }
            guard error == nil, let bytes, !bytes.isEmpty else { self.close(id); return }
            self.event("原生端口收到数据")
            let backend = NWConnection(host: "::1", port: port, using: .tcp)
            self.sockets[id] = [peer, backend]
            backend.stateUpdateHandler = { [weak self] state in
                if case .failed = state { self?.close(id) }
            }
            backend.start(queue: self.queue)
            backend.send(content: bytes, completion: .contentProcessed { [weak self] error in
                guard let self, self.sockets[id] != nil else { return }
                guard error == nil else { self.event("本机转发失败"); self.close(id); return }
                self.event("首批数据已送往本机配对服务")
                self.pump(id, from: 0)
                self.pump(id, from: 1, firstReply: true)
            })
        }
    }

    // One outstanding read and write per direction. No payload is logged.
    private func pump(_ id: UUID, from: Int, firstReply: Bool = false) {
        guard let pair = sockets[id], pair.count == 2 else { return }
        pair[from].receive(minimumIncompleteLength: 1, maximumLength: 32768) { [weak self] data, _, done, error in
            guard let self, let current = self.sockets[id] else { return }
            guard let data, !data.isEmpty else { self.close(id); return }
            let terminal = done || error != nil
            current[1 - from].send(content: data, completion: .contentProcessed { [weak self] sendError in
                guard let self, self.sockets[id] != nil else { return }
                if firstReply && sendError == nil { self.event("首条响应已交给原生连接") }
                if terminal || sendError != nil { self.close(id) }
                else { self.pump(id, from: from) }
            })
        }
    }

    private func close(_ id: UUID) {
        guard let pair = sockets.removeValue(forKey: id) else { return }
        for socket in pair { socket.cancel() }
        event("连接关闭")
    }

    func stop() { queue.async { [self] in shutdown() } }
    private func shutdown() {
        stopped = true
        pending?.resume(throwing: CancellationError())
        pending = nil
        listener?.cancel()
        listener = nil
        for id in Array(sockets.keys) { close(id) }
    }
}
