#!/bin/bash
# A separate simulator app exposes two documents to Files. Deep's own journal
# stays private and the test goes through the same picker as a user.
set -euo pipefail
device=$1
dir="$RUNNER_TEMP/DeepFixtures"
bundle="$dir/Fixtures.app"
mkdir -p "$bundle"
cat > "$dir/Fixtures.swift" <<'SWIFT'
import SwiftUI

struct ExportPicker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let files = ["Deep-starter", "Deep-archive"].map { name in
            Bundle.main.url(forResource: name, withExtension: "json")!
        }
        return UIDocumentPickerViewController(forExporting: files, asCopy: true)
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

@main struct Fixtures: App {
    @State private var saving = false
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 24) {
                Button("Export samples") { saving = true }
                Button("Copy starter text") {
                    UIPasteboard.general.string = try! String(contentsOf: Bundle.main.url(forResource: "Deep-starter", withExtension: "json")!, encoding: .utf8)
                }
                Button("Copy both backups") {
                    UIPasteboard.general.items = ["Deep-starter", "Deep-archive"].map { name in
                        ["public.json": try! Data(contentsOf: Bundle.main.url(forResource: name, withExtension: "json")!)]
                    }
                }
            }
            .sheet(isPresented: $saving) { ExportPicker() }
        }
    }
}

SWIFT
xcrun swiftc -parse-as-library -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target "$(uname -m)-apple-ios17.0-simulator" "$dir/Fixtures.swift" -o "$bundle/Fixtures"
echo '{"version":1,"dailyItems":[],"sessions":[{"id":"p","task":"Writing","startedAt":1765015200000,"durationSeconds":300}]}' > "$bundle/Deep-starter.json"
echo '{"version":3,"dailyItems":[],"sessions":[{"id":"p","task":"Writing","startedAt":1765015200000,"durationSeconds":300,"mood":8},{"id":"q","task":"Reading","startedAt":1765011600000,"durationSeconds":900}]}' > "$bundle/Deep-archive.json"
python3 - "$bundle/Info.plist" <<'PY'
import plistlib, sys
info = dict(CFBundleIdentifier="org.example.DeepFixtures", CFBundleExecutable="Fixtures",
            CFBundleName="Deep samples", CFBundleDisplayName="Deep samples", CFBundleVersion="1",
            CFBundlePackageType="APPL", CFBundleShortVersionString="1.0", MinimumOSVersion="17.0",
            CFBundleSupportedPlatforms=["iPhoneSimulator"], UIDeviceFamily=[1, 2], UILaunchScreen={})
with open(sys.argv[1], "wb") as out:
    plistlib.dump(info, out)
PY
codesign --force --sign - "$bundle"
xcrun simctl install "$device" "$bundle"
