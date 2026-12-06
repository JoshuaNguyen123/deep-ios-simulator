#!/bin/bash
# Install two ordinary apps on the disposable simulator so the selected and
# unselected cases can be tested independently of Apple's built-in apps.
set -eu
device=$1
dir="$RUNNER_TEMP/picker-fixtures"
mkdir -p "$dir"
cat > "$dir/Fixture.swift" <<'SWIFT'
import SwiftUI
@main struct Fixture: App {
    @State private var taps = 0
    var body: some Scene {
        WindowGroup {
            VStack {
                Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Fixture")
                Button("Open page") { taps += 1 }.accessibilityIdentifier("fixture.open")
                Text("Page \(taps)").accessibilityIdentifier("fixture.page")
            }
        }
    }
}
SWIFT
sdk=$(xcrun --sdk iphonesimulator --show-sdk-path)
xcrun swiftc -parse-as-library -sdk "$sdk" -target "$(uname -m)-apple-ios17.0-simulator" "$dir/Fixture.swift" -o "$dir/Fixture"
for variant in ReadingBreak DeskNotes; do
  if [[ "$variant" == ReadingBreak ]]; then title="Reading Break"; group=games; else title="Desk Notes"; group=productivity; fi
  bundle="$dir/$variant.app"
  mkdir -p "$bundle"
  cp "$dir/Fixture" "$bundle/Fixture"
  python3 - "$bundle/Info.plist" "$title" "$variant" "$group" <<'PY'
import plistlib,sys
path,title,variant,category=sys.argv[1:]
info=dict(CFBundleIdentifier="org.example.deepqa."+variant, CFBundleExecutable="Fixture", CFBundleName=variant,
          CFBundleDisplayName=title, CFBundleVersion="1",CFBundleShortVersionString="1.0",MinimumOSVersion="17.0",
          CFBundlePackageType="APPL", CFBundleDevelopmentRegion="en",CFBundleInfoDictionaryVersion="6.0",
          CFBundleSupportedPlatforms=["iPhoneSimulator"],UIDeviceFamily=[1], UILaunchScreen={},
          UIApplicationSceneManifest={"UIApplicationSupportsMultipleScenes":False,"UISceneConfigurations":{}},
          LSApplicationCategoryType="public.app-category."+category)
with open(path,"wb") as f:plistlib.dump(info,f)
PY
  codesign --force --sign - "$bundle"
  xcrun simctl install "$device" "$bundle"
done
