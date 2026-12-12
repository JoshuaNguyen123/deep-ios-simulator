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

struct OpenInButton: UIViewControllerRepresentable {
    let name: String
    final class Presenter: UIViewController {
        let name: String
        var sending: UIDocumentInteractionController?
        init(_ name: String) { self.name=name; super.init(nibName:nil,bundle:nil) }
        required init?(coder: NSCoder) { fatalError() }
        override func loadView() {
            let button = UIButton(type:.system)
            button.setTitle("Open " + name, for:.normal)
            button.addTarget(self,action:#selector(offer),for:.touchUpInside)
            view = button
        }
        @objc func offer() {
            let url = Bundle.main.url(forResource:name, withExtension:"json")!
            let docs = UIDocumentInteractionController(url:url)
            docs.uti = "public.json"
            sending = docs
            docs.presentOpenInMenu(from:view.bounds,in:view,animated:true)
        }
    }
    func makeUIViewController(context:Context) -> Presenter { Presenter(name) }
    func updateUIViewController(_ controller:Presenter,context:Context) { }
}

struct ExportPicker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let batch = ProcessInfo.processInfo.environment["DEEP_SAMPLE_BATCH"]!
        let files = ["starter", "archive"].map { name in
            let source = Bundle.main.url(forResource: "Deep-" + name, withExtension: "json")!
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(batch + "-" + name + ".json")
            try! Data(contentsOf: source).write(to: file)
            return file
        }
        return UIDocumentPickerViewController(forExporting: files, asCopy: true)
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}

@main struct Fixtures: App {
    @State private var saving = false
    @State private var copied = ""
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 24) {
                Text(copied)
                OpenInButton(name: "Deep-starter").frame(height: 44)
                OpenInButton(name: "Deep-archive").frame(height: 44)
                Button("Export samples") { saving = true }
                Button("Copy starter text") {
                    let url = Bundle.main.url(forResource: "Deep-starter", withExtension: "json")!
                    UIPasteboard.general.setItems([["public.utf8-plain-text": try! String(contentsOf: url, encoding: .utf8)]],
                                                 options: [.localOnly: true])
                    copied = "Copied text"
                }
                Button("Copy both backups") {
                    let items = ["Deep-starter", "Deep-archive"].map { name in
                        ["public.json": try! Data(contentsOf: Bundle.main.url(forResource: name, withExtension: "json")!)]
                    }
                    UIPasteboard.general.setItems(items, options: [.localOnly: true])
                    copied = "Copied \(UIPasteboard.general.numberOfItems) documents"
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
