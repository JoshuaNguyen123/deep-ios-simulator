#!/bin/bash
set -euo pipefail
device=$1
dir="$RUNNER_TEMP/transfer-library"
bundle="$dir/Library.app"
mkdir -p "$bundle"
cat > "$dir/Library.swift" <<'SWIFT'
import SwiftUI
import UniformTypeIdentifiers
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

struct ExportDocument: Identifiable {
    let url: URL
    var id: URL { url }
}
struct SaveBackup: UIViewControllerRepresentable {
    let document: ExportDocument
    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [document.url], asCopy: true)
    }
    func updateUIViewController(_ viewController: UIDocumentPickerViewController, context: Context) { }
}
@main struct TransferLibrary: App {
    @State private var status = "Preparing backups"
    @State private var export: ExportDocument?
    private let names = ["Deep starter", "Deep research archive"]
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 24) {
                Text(status)
                ForEach(names, id: \.self) { name in
                    OpenInButton(name:name).frame(height:44)
                    Button("Save " + name) {
                        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("Saved " + name + ".json")
                        let source = Bundle.main.url(forResource: name, withExtension: "json")!
                        do {
                            if !FileManager.default.fileExists(atPath: temp.path) { try FileManager.default.copyItem(at:source,to:temp) }
                            export = ExportDocument(url:temp)
                        } catch { status = error.localizedDescription }
                    }
                }
            }
            .sheet(item: $export) { document in SaveBackup(document:document) }
            .task {
                do {
                    let directory = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                    for name in names {
                        let source = Bundle.main.url(forResource: name, withExtension: "json")!
                        let target = directory.appendingPathComponent(source.lastPathComponent)
                        if !FileManager.default.fileExists(atPath: target.path) { try FileManager.default.copyItem(at: source, to: target) }
                        let kind = try target.resourceValues(forKeys:[.contentTypeKey]).contentType
                        let json = kind?.conforms(to:.json) ?? false
                        let data = kind?.conforms(to:.data) ?? false
                        NSLog("DEEP_FILE_KIND %@ %@ json %d data %d", target.lastPathComponent, kind?.identifier ?? "none", json, data)
                        // Change the order of the two sizes to test whether the choice depends on its position in Files.
                        let second = name == "Deep starter" ? "Alpha small sample.json" : "Zulu complete archive.json"
                        let copy = directory.appendingPathComponent(second)
                        if !FileManager.default.fileExists(atPath:copy.path) { try FileManager.default.copyItem(at:source,to:copy) }
                    }
                    status = "Backups available in Files"
                } catch { status = error.localizedDescription }
            }
        }
    }
}
SWIFT
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun swiftc -parse-as-library -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator" "$dir/Library.swift" -o "$bundle/Library"
cp .github/fixtures/transfer/desktop-v3.json "$bundle/Deep research archive.json"
cp .github/fixtures/transfer/starter-v1.json "$bundle/Deep starter.json"
python3 - "$bundle/Info.plist" <<'PY'
import plistlib,sys
info=dict(CFBundleIdentifier="org.example.deepqa.TransferLibrary", CFBundleExecutable="Library",
          CFBundleName="Deep transfer samples",CFBundleDisplayName="Deep transfer samples",
          CFBundleVersion="1",CFBundleShortVersionString="1.0",MinimumOSVersion="17.0",
          CFBundlePackageType="APPL",CFBundleDevelopmentRegion="en",CFBundleInfoDictionaryVersion="6.0",
          CFBundleSupportedPlatforms=["iPhoneSimulator"],UIDeviceFamily=[1,2],UIFileSharingEnabled=True,
          LSSupportsOpeningDocumentsInPlace=True,UILaunchScreen={})
with open(sys.argv[1],"wb") as f:plistlib.dump(info,f)
PY
codesign --force --sign - "$bundle"
xcrun simctl install "$device" "$bundle"
xcrun simctl launch "$device" org.example.deepqa.TransferLibrary
fixture_data=$(xcrun simctl get_app_container "$device" org.example.deepqa.TransferLibrary data)
for i in {1..25}; do [[ -f "$fixture_data/Documents/Deep research archive.json" ]] && break; sleep 1; done
cmp "$fixture_data/Documents/Deep research archive.json" ".github/fixtures/transfer/desktop-v3.json"
cmp "$fixture_data/Documents/Deep starter.json" ".github/fixtures/transfer/starter-v1.json"
xcrun simctl terminate "$device" org.example.deepqa.TransferLibrary
xcrun simctl launch "$device" com.apple.DocumentsApp
sleep 4
xcrun simctl terminate "$device" com.apple.DocumentsApp
