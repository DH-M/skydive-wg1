from pathlib import Path
import sys,shutil
root=Path(sys.argv[1])
def patch(file,changes):
 p=root/file
 s=p.read_text()
 for old,new in changes:
  assert s.count(old)==1,old
  s=s.replace(old,new)
 p.write_text(s)
patch('PairingOperation.swift',[
('    private var didCleanUp = false','    private var relay: WG26Listener?\n    private var didCleanUp = false'),
('            let events = await bonjour.pairingAdvertisement(\n                port,','''            let host = configuration.controllerDisplayName
            let advertised: UInt16
            if host.hasPrefix("WG2.7-N") {
                let bridge = WG26Listener(attempt: host)
                relay = bridge
                advertised = try await bridge.open(target: port)
            } else {
                advertised = port
            }
            try Task.checkCancellation()
            guard !didCleanUp else { throw CancellationError() }
            UserDefaults.standard.set(Int(advertised), forKey: "wg26.bound")
            let events = await bonjour.pairingAdvertisement(
                advertised,'''),
('        didCleanUp = true','        didCleanUp = true\n        relay?.stop()\n        relay = nil')])
patch('FoundationBonjour.swift',[
('    private var service: NetService?\n\n    func start(\n        advertisement:', '    private var service: NetService?\n    private var wgResolver: NetService?\n\n    func start(\n        advertisement:'),
('        self.service = nil\n        handler = nil','''        wgResolver?.delegate = nil
        wgResolver?.stop()
        wgResolver = nil
        self.service = nil
        handler = nil'''),
('''    func netServiceDidPublish(_: NetService) {
        guard service != nil else {
            return
        }
        handler?(.published)
    }''','''    func netServiceDidPublish(_ sender: NetService) {
        guard sender === service else { return }
        let defaults = UserDefaults.standard
        defaults.set(sender.port, forKey: "wg26.published")
        defaults.set(defaults.integer(forKey: "wg26.last"), forKey: "wg26.previous")
        defaults.set(sender.port, forKey: "wg26.last")
        let query = NetService(domain: sender.domain, type: sender.type, name: sender.name)
        query.includesPeerToPeer = true
        query.delegate = self
        wgResolver = query
        query.resolve(withTimeout: 4)
        handler?(.published)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard sender === wgResolver else { return }
        UserDefaults.standard.set(sender.port, forKey: "wg26.resolved")
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        guard sender === wgResolver else { return }
        UserDefaults.standard.set(-1, forKey: "wg26.resolved")
    }''')])
shutil.copyfile(Path(__file__).with_name('WG26Listener.swift'),root/'WG26Listener.swift')
