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
@main struct Fixtures: App {
    var body: some Scene {
        WindowGroup {
            Text("Deep import samples").task {
                for name in ["Deep starter", "Deep archive"] {
                    let file = Bundle.main.url(forResource: name, withExtension: "json")!
                    let target = URL.documentsDirectory.appending(path: file.lastPathComponent)
                    try! Data(contentsOf: file).write(to: target, options: .atomic)
                }
            }
        }
    }
}
SWIFT
xcrun swiftc -parse-as-library -sdk "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
  -target "$(uname -m)-apple-ios17.0-simulator" "$dir/Fixtures.swift" -o "$bundle/Fixtures"
echo '{"version":1,"dailyItems":[],"sessions":[{"id":"p","task":"Writing","startedAt":1765015200000,"durationSeconds":300}]}' > "$bundle/Deep starter.json"
echo '{"version":3,"dailyItems":[],"sessions":[{"id":"p","task":"Writing","startedAt":1765015200000,"durationSeconds":300,"mood":8},{"id":"q","task":"Reading","startedAt":1765011600000,"durationSeconds":900}]}' > "$bundle/Deep archive.json"
python3 - "$bundle/Info.plist" <<'PY'
import plistlib, sys
info = dict(CFBundleIdentifier="org.example.DeepFixtures", CFBundleExecutable="Fixtures",
            CFBundleName="Deep samples", CFBundleDisplayName="Deep samples", CFBundleVersion="1",
            CFBundlePackageType="APPL", CFBundleShortVersionString="1.0", MinimumOSVersion="17.0",
            CFBundleSupportedPlatforms=["iPhoneSimulator"], UIDeviceFamily=[1, 2], UILaunchScreen={},
            UIFileSharingEnabled=True, LSSupportsOpeningDocumentsInPlace=True)
with open(sys.argv[1], "wb") as out:
    plistlib.dump(info, out)
PY
codesign --force --sign - "$bundle"
xcrun simctl install "$device" "$bundle"
xcrun simctl launch "$device" org.example.DeepFixtures
data=$(xcrun simctl get_app_container "$device" org.example.DeepFixtures data)
for i in {1..30}; do
    [[ -f "$data/Documents/Deep archive.json" ]] && break
    sleep 1
done
for name in "Deep starter" "Deep archive"; do
    cmp "$bundle/$name.json" "$data/Documents/$name.json"
done
xcrun simctl terminate "$device" org.example.DeepFixtures
