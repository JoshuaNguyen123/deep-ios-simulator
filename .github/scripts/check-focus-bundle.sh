#!/bin/bash
set -euo pipefail

artifacts=$1
configuration=$2
app="$artifacts/Build/Products/$configuration-iphonesimulator/Deep.app"
intermediates="$artifacts/Build/Intermediates.noindex/Deep.build/$configuration-iphonesimulator"
monitor="$app/PlugIns/DeepFocusMonitor.appex"
widget="$app/PlugIns/DeepLockScreen.appex"
plist=/usr/libexec/PlistBuddy

for product in "$app" "$monitor" "$widget"; do
  plutil -lint "$product/PrivacyInfo.xcprivacy"
  test "$("$plist" -c 'Print :NSPrivacyTracking' "$product/PrivacyInfo.xcprivacy")" = false
done
test -f "$app/Landscapes/Catalog.json"
test "$(find "$app/Landscapes" -name '*.jpg' | wc -l | tr -d ' ')" -ge 154
test -x "$app/Deep"
test -x "$monitor/DeepFocusMonitor"
test -x "$widget/DeepLockScreen"
bundle=$("$plist" -c 'Print :CFBundleIdentifier' "$app/Info.plist")
group=$("$plist" -c 'Print :DeepAppGroup' "$app/Info.plist")
[[ "$group" == group.* ]]
test "$("$plist" -c 'Print :CFBundleIdentifier' "$monitor/Info.plist")" = "$bundle.FocusMonitor"
test "$("$plist" -c 'Print :CFBundleIdentifier' "$widget/Info.plist")" = "$bundle.LockScreen"
test "$("$plist" -c 'Print :DeepAppGroup' "$monitor/Info.plist")" = "$group"
test "$("$plist" -c 'Print :DeepAppGroup' "$widget/Info.plist")" = "$group"
test "$("$plist" -c 'Print :NSExtension:NSExtensionPointIdentifier' "$monitor/Info.plist")" = com.apple.deviceactivity.monitor-extension
test "$("$plist" -c 'Print :NSExtension:NSExtensionPrincipalClass' "$monitor/Info.plist")" = DeepFocusMonitor.FocusMonitor
for bundleFile in Deep.app DeepFocusMonitor.appex; do
  target=${bundleFile%.*}
  entitlements="$intermediates/$target.build/$bundleFile-Simulated.xcent"
  test "$("$plist" -c 'Print :com.apple.developer.family-controls' "$entitlements")" = true
  test "$("$plist" -c 'Print :com.apple.security.application-groups:0' "$entitlements")" = "$group"
done
widgetEntitlements="$intermediates/DeepLockScreen.build/DeepLockScreen.appex-Simulated.xcent"
test "$("$plist" -c 'Print :com.apple.security.application-groups:0' "$widgetEntitlements")" = "$group"
