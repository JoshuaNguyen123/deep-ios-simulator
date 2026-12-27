# Deep Personal for iPhone

Deep Personal is a native build for testing on your own iPhone running iOS 17 or later. It works with Xcode’s free Personal Team. It keeps the journal, planning, task dial, focus timer, local alerts, reflections, growth, analytics, themes, exports and Siri shortcuts, and shows the running session in a Live Activity with Pause and +5 min. It has a Start Focus widget for the Home and Lock Screen, and Start Focus and History actions when you hold the app icon. On iOS 18 it adds a Start Focus button for Control Center. It omits Screen Time blocking and the widgets that show your timer or last task, which need extra entitlements. The full Deep project keeps those features.

## Run on your phone

1. On a Mac, install Xcode from Apple. Use an Xcode version compatible with your iPhone’s iOS version. Open **Xcode → Settings → Accounts** and add your own Apple Account.
2. If you downloaded the prepared ZIP, unzip it and open **DeepPersonal.xcodeproj**. If you cloned the full source instead, run `python3 ios/Personal/prepare.py` once from the repository root on the Mac, then open **ios/DeepPersonal.xcodeproj**. Regenerating can overwrite local signing settings.
3. In the project navigator, select the blue project, then the **Deep** target. In **Signing & Capabilities**, keep automatic signing on and select your **Personal Team**. Do the same for the **DeepLockScreen** target. The identifier includes the team ID. If Xcode needs another one, choose a unique identifier and keep using it when you reinstall.
4. Connect and unlock your iPhone, trust the Mac and select your phone as the run destination. Press **⌘R**. If iOS asks, enable **Settings → Privacy & Security → Developer Mode**, restart as directed and confirm on the phone. Trust your own developer entry if prompted under **General → VPN & Device Management**. Run again.
5. Open **Today → Alerts, Calendar and Reminders**. Scroll to Notifications, turn on **Notify when finished** and tap **Allow**.

## Test local notifications

1. Tap **Send test alert in 10 seconds** once. Lock the iPhone immediately. Look for **Deep test notification**. Each tap replaces a pending test. This does not start or change a focus session.
2. Repeat with Deep open to check the foreground banner. The scheduled time only confirms that iOS accepted the request. Check that you actually see it.
3. Try a real session. In Today, add a short task such as **Read 1m**. Check the displayed duration, start the timer and lock the phone. Look for **Focus block complete** and tap it to reopen Deep.

If you miss an alert, check Notification Center. In Settings → Notifications → Deep Personal, allow notifications and enable Lock Screen, Banners and Sounds. Check Focus, Scheduled Summary and silent mode. If you wear an Apple Watch, also check for alerts there. No remote push service, internet connection, Calendar or Reminders access is needed for these tests after installation.

## Keep the journal

Free provisioning expires after seven days. Run again from the same project, Apple Account and bundle ID. Do not delete the app to renew it. Before renewal, save a copy from **History → Data & privacy → Export my data**. Files contain readable private text. Use Restore from file on the same screen to restore an iPhone journal JSON or add missing sessions from CSV. The desktop importer is separate.

The browser preview, Deep Personal and a later TestFlight installation have separate storage. Use test tasks until you have verified the build. Avoid installing both native variants together if you rely on Reminders links because iOS decides which app opens a shared URL scheme.

## Testing with others

Apple’s free Personal Team is for personal use. An unsigned archive or a build signed for your own device cannot be sent as a universal install link. Other developers can build their own copy using their own Mac, Apple Account and device. Keep signing material and account details private. For a group beta use TestFlight through the Apple Developer Program. See [Apple’s free provisioning limits](https://developer.apple.com/support/compare-memberships/) and [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device).
