"""Isolated trial using the older SDK. Keep the iOS 27 device minimum."""
from pathlib import Path
def patch(filename, edits):
    p = Path(filename)
    s = p.read_text()
    for a, b in edits:
        assert a in s, a
        s = s.replace(a,b)
    p.write_text(s)
patch("Scripts/build-glide-pairing.sh", [
    ("bash Scripts/build-protocol-xcframework.sh", """sed -i '' 's/\^Xcode 27/^Xcode 26/' Scripts/build-protocol-xcframework.sh
bash Scripts/build-protocol-xcframework.sh""")])
patch("Scripts/build-macos.sh", [
    ("^Xcode 27","^Xcode 26"),
    ("xcodegen generate", """sed -i '' -e 's/swift-tools-version: 6.4/swift-tools-version: 6.3/' -e 's/\.iOS(\.v27)/.iOS("27.0")/' .build/devicehub/Packages/DeviceHubKit/Package.swift
xcodegen generate""")])
