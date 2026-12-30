#!/bin/bash
# Work on a private build copy. Keep DeviceHub's pinned checkout and verification intact.
set -euo pipefail
project_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$project_root/.build/devicehub"
python3 BuildSupport/bootstrap_idevice.py
out="$PWD/../glide-pairing"
mkdir -p "$out"/{Rust,Vendor}
cp -R Scripts BuildSupport "$out/"
rsync -a --exclude=.git Vendor/idevice/ "$out/Vendor/idevice/"
cp -R Rust/{Cargo.toml,Cargo.lock,DeviceHubFFI} "$out/Rust/"
cd "$out"
python3 - "$project_root" <<'PY'
import hashlib
import json
from pathlib import Path
import subprocess
import sys

project = Path(sys.argv[1])
lock = Path('Rust/Cargo.lock')
lock_spec = json.loads((project / 'dependencies.json').read_text())['deviceHub']['rustLockPatch']
lock_patch = project / lock_spec['path']
if hashlib.sha256(lock.read_bytes()).hexdigest() != lock_spec['before']:
    raise SystemExit('Pinned Device Hub Cargo.lock checksum differs.')
if hashlib.sha256(lock_patch.read_bytes()).hexdigest() != lock_spec['sha256']:
    raise SystemExit('Device Hub Cargo.lock patch checksum differs.')
subprocess.run(['patch', '--batch', '--forward', '-F', '0', str(lock), str(lock_patch)], check=True)
if hashlib.sha256(lock.read_bytes()).hexdigest() != lock_spec['after']:
    raise SystemExit('Patched Device Hub Cargo.lock checksum differs.')

def patch(path, changes):
    p = Path(path)
    s = p.read_text()
    for before,after in changes:
        assert s.count(before)==1, before
        s = s.replace(before,after)
    p.write_text(s)
patch('Vendor/idevice/idevice/Cargo.toml', [
('rsa = { version = "0.9", optional = true, features = ["sha2"] }',
 'rsa = { version = "0.9", optional = true, features = ["sha2"] }\nrand_core = { version = "0.6", optional = true, features = ["getrandom"] }'),
('  "dep:sha2",\n  "dep:rsa",\n]\nrestore = [', '  "dep:sha2",\n  "dep:rand_core",\n]\nrestore = [')])
# Remote pairing uses Ed25519. Import its signing trait and the OS RNG directly.
patch('Vendor/idevice/idevice/src/remote_pairing/mod.rs', [
('use ed25519_dalek::{Signature, VerifyingKey};', 'use ed25519_dalek::{Signature, Signer, VerifyingKey};'),
('use rsa::{rand_core::OsRng, signature::SignerMut};', 'use rand_core::OsRng;')])
patch('Vendor/idevice/idevice/src/remote_pairing/rp_pairing_file.rs', [
('use rsa::rand_core::OsRng;', 'use rand_core::OsRng;')])
patch('Vendor/idevice/idevice/src/remote_pairing/responder.rs', [
('use rsa::signature::SignerMut as _;', 'use ed25519_dalek::Signer as _;'),
('    inner: R,\n    host_info: PairableHostInfo,','    inner: R,\n    pending_code: Option<Zeroizing<String>>,\n    host_info: PairableHostInfo,'),
('            sequence_number: 0,','            pending_code: None,\n            sequence_number: 0,'),
('    pub fn new(inner: R, host_info: PairableHostInfo) -> Self {','''    pub fn new_code() -> Zeroizing<String> {
        Zeroizing::new(format!("{:06}", rand::rng().random_range(0..1_000_000)))
    }

    pub fn with_code(mut self, code: Zeroizing<String>) -> Self {
        self.pending_code = Some(code);
        self
    }

    pub fn new(inner: R, host_info: PairableHostInfo) -> Self {'''),
('let pin = format!("{:06}", rand::rng().random_range(0..1_000_000));','let pin = self.pending_code.take().unwrap_or_else(Self::new_code);'),
('deliver_pin_before_m2(pin, pin_callback,','deliver_pin_before_m2(pin.to_string(), pin_callback,')])
# Only record constant event labels and elapsed time, never protocol data.
patch('Vendor/idevice/idevice/src/remote_pairing/responder.rs', [
('    async fn handshake(&mut self) -> Result<(), IdeviceError> {','''    async fn handshake(&mut self) -> Result<(), IdeviceError> {
        self.wg25_start = Some(std::time::Instant::now());
        self.wg25_event("read");'''),
('    pending_code: Option<Zeroizing<String>>,','''    wg25_start: Option<std::time::Instant>,
    pending_code: Option<Zeroizing<String>>,'''),
('            pending_code: None,','''            wg25_start: None,
            pending_code: None,'''),
('    pub fn new_code() -> Zeroizing<String> {','''    fn wg25_event(&self, label: &'static str) {
        use std::io::Write as _;
        let Some(start) = self.wg25_start else { return };
        let path = std::env::temp_dir().join("wg26-handshake");
        if let Ok(mut f) = std::fs::OpenOptions::new().create(true).append(true).open(path) {
            let _ = writeln!(f, "{} {}", start.elapsed().as_millis(), label);
        }
    }

    pub fn new_code() -> Zeroizing<String> {'''),
('        self.handshake().await?;','''        if let Err(err) = self.handshake().await {
            self.wg25_event("handshake_error");
            return Err(err);
        }'''),
('        let request = self.inner.recv_plain().await?;','''        let request = self.inner.recv_plain().await?;
        self.wg25_event("decoded");'''),
('            return Err(IdeviceError::UnexpectedResponse(\n                "device requested pair-verify; only device-initiated pair-setup is supported"','''            self.wg25_event("verify_requested");
            return Err(IdeviceError::UnexpectedResponse(
                "device requested pair-verify; only device-initiated pair-setup is supported"'''),
('        self.send_plain(response).await','''        self.wg25_event("writing");
        let result = self.send_plain(response).await;
        self.wg25_event(if result.is_ok() { "written" } else { "write_error" });
        result'''),
('        let m1 = self.recv_pairing_tlv().await?;','''        self.wg25_event("setup_wait");
        let m1 = self.recv_pairing_tlv().await?;
        self.wg25_event("setup_read");'''),
('        deliver_pin_before_m2(pin.to_string(), pin_callback, || self.send_pairing_tlv(&m2)).await?;','''        self.wg25_event("callback");
        deliver_pin_before_m2(pin.to_string(), pin_callback, || self.send_pairing_tlv(&m2)).await?;
        self.wg25_event("setup_written");''')])
patch('Rust/DeviceHubFFI/src/protocol.rs',[
('    let listener = bind_pairing_listener(operation.requested_port)?;', '''    let relay = operation.display_name.starts_with("WG2.8-N");
    let listener = wg26_bind(operation.requested_port, relay)?;'''),
('fn bind_pairing_listener(port: u16) -> Result<TcpListener, PublicFailure> {','''#[cfg(test)]
fn bind_pairing_listener(port: u16) -> Result<TcpListener, PublicFailure> {
    wg26_bind(port, false)
}

fn wg26_bind(port: u16, relay: bool) -> Result<TcpListener, PublicFailure> {'''),
('SocketAddrV6::new(Ipv6Addr::UNSPECIFIED, port, 0, 0)','SocketAddrV6::new(if relay { Ipv6Addr::LOCALHOST } else { Ipv6Addr::UNSPECIFIED }, port, 0, 0)'),
('    let (stream, _) = listener.accept().await.map_err(|_| {','''    // Only anonymous milestones cross into the app sandbox. Never store payloads.
    let marker = std::env::temp_dir().join("wg26-pair-stage");
    let started = std::time::Instant::now();
    let mut history = String::new();
    let mut mark = |stage: &[u8]| {
        use std::fmt::Write as _;
        if history.len() > 1400 { history.clear(); }
        let _ = writeln!(history, "{} {}", started.elapsed().as_millis(), String::from_utf8_lossy(stage));
        let _ = std::fs::write(&marker, history.as_bytes());
    };
    mark(b"listen");
    let mut pending = tokio::task::JoinSet::<Option<TcpStream>>::new();
    let stream = loop {
        tokio::select! {
            result = pending.join_next(), if !pending.is_empty() => {
                if let Some(Ok(Some(ready))) = result {
                    mark(b"data");
                    break ready;
                }
                mark(b"idle");
            }
            incoming = listener.accept(), if pending.len() < 4 => {
                let (candidate, _) = incoming.map_err(|_| {'''),
('    })?;\n    emitter.phase(DhConnectionPhase::Pairing, DhSessionState::Running)?;', '''                })?;
                mark(b"tcp");
                pending.spawn(async move {
                    let mut first = [0u8; 1];
                    match tokio::time::timeout(Duration::from_secs(8), candidate.peek(&mut first)).await {
                        Ok(Ok(1)) => Some(candidate),
                        _ => None,
                    }
                });
            }
        }
    };
    drop(pending);
    drop(listener);
    let _ = stream.set_nodelay(true);
    emitter.phase(DhConnectionPhase::Pairing, DhSessionState::Running)?;'''),
('    let deadline = tokio::time::sleep(Duration::from_secs(120));\n    tokio::pin!(deadline);\n',''),
("                _ = &mut deadline => break 'probe Ok(()),\n",""),
('            tokio::time::sleep(Duration::from_secs(1)).await;\n            Ok::<(), PublicFailure>(())','            tokio::time::sleep(Duration::from_millis(65)).await;\n            Ok::<(), PublicFailure>(())'),
('                     ControlCommand::ReleaseAllInput)','''                     ControlCommand::HardwareButton(crate::model::HardwareButtonIntent {
                         button: DhHardwareButton::Home, phase: DhButtonPhase::Tap
                     }) | ControlCommand::ReleaseAllInput)'''),
('    let screenshot = stage(\n        SCREENSHOT_TIMEOUT,','''    read_probe_frame(&mut screenshot_client, emitter).await
}

async fn read_probe_frame(
    screenshot_client: &mut ScreenCaptureServiceClient<Box<dyn idevice::ReadWrite>>,
    emitter: &EventEmitter,
) -> Result<crate::png::PngDimensions, PublicFailure> {
    let screenshot = stage(
        SCREENSHOT_TIMEOUT,'''),
("    let result = 'probe: loop {", """    let mut screen = open_screenshot_service(readiness, adapter, handshake).await?;
    let result = 'probe: loop {"""),
('            let dimensions = capture_screenshot(readiness, adapter, handshake, emitter).await?;', '''            // Reuse the service between frames. Reconnect if iOS closes it.
            let dimensions = match read_probe_frame(&mut screen, emitter).await {
                Ok(frame) => frame,
                Err(_) => {
                    screen = open_screenshot_service(readiness, adapter, handshake).await?;
                    read_probe_frame(&mut screen, emitter).await?
                }
            };'''),
('    emitter.listener_ready(port)?;', '''    // Before Bonjour publication, exercise this listener with no payload.
    // Accept and discard each test connection before the real pairing loop.
    let mut tests = [false; 2];
    for (idx, addr) in ["127.0.0.1", "::1"].iter().enumerate() {
        if relay && idx == 0 { continue; }
        let probe = async {
            let tx = TcpStream::connect((*addr, port)).await.ok()?;
            let local = tx.local_addr().ok()?;
            let (_rx, peer) = listener.accept().await.ok()?;
            Some(peer.port() == local.port() && peer.ip().to_canonical() == local.ip().to_canonical())
        };
        tests[idx] = matches!(tokio::time::timeout(Duration::from_millis(850), probe).await, Ok(Some(true)));
    }
    let _ = std::fs::write(std::env::temp_dir().join("wg26-selftest"), [tests[0] as u8, tests[1] as u8]);
    emitter.listener_ready(port)?;
    let code = PairableHost::<RpPairingSocket<TcpStream>>::new_code();
    emitter.pairing_code(code.to_string())?;'''),
('let mut host = PairableHost::new(socket, host_info);','let mut host = PairableHost::new(socket, host_info).with_code(code);')])
# The dependency in this build directory is the verified snapshot with the change above.
p=Path('Scripts/build-protocol-xcframework.sh')
s=p.read_text().replace('python3 "$REPOSITORY_ROOT/BuildSupport/bootstrap_idevice.py"','')
p.write_text(s)
PY
python3 ../../Scripts/enable-quick-launch.py
bash Scripts/build-protocol-xcframework.sh
rsync -a Rust/Artifacts/DeviceHubFFI.xcframework/ ../devicehub/Rust/Artifacts/DeviceHubFFI.xcframework/
