# Deep for iPhone release checks

The iPhone app uses a local journal and works offline.

## Before distribution

1. Use the full Deep scheme. Set the registered `DEEP_BUNDLE_IDENTIFIER`, `DEEP_APP_GROUP`, development team and build number for the app and both extensions. Keep the example identifiers for simulator fixtures only. See [signing and device acceptance](../FocusBlocking.md#signing-on-an-iphone) for the Family Controls distribution requirements.
2. Run the iPhone simulator workflow on the candidate revision. Include compact iOS 18 and large iOS 26, light and dark appearances, the monitor checks, the real 25-minute background test and an upgrade from an earlier journal. Also verify the deployment minimum of iOS 17 on a compatible device.
3. Archive a Release build for iPhone and export it for App Store Connect. On a Mac, run the following from the repository root with the actual identifiers and export path in the environment. Use a fresh directory so an old app cannot pass by mistake.

```sh
set -eu
destination=$(mktemp -d)
ditto -x -k "$IPA_PATH" "$destination"
python3 ios/Release/verify.py "$destination/Payload/Deep.app" \
  --team "$DEVELOPMENT_TEAM" --bundle "$DEEP_BUNDLE_IDENTIFIER" --group "$DEEP_APP_GROUP"
```

This reads the signed app and embedded profiles locally. It does not upload the build. The checks cover the distribution profile type and expiry, signed identifiers, shared group, required Family Controls entitlements, version consistency and privacy declarations. Apple still needs to validate the export. Run the fixture tests with `python3 -B -m unittest discover -s ios/Release`.

## TestFlight acceptance

Use synthetic tasks and a separate test journal. Record the build, device, OS, settings and result of each check. Keep personal journal content out of screenshots and logs.

- Install fresh and enable Airplane Mode. Decline optional access. Start Free focus, pause, resume, finish and save. Reopen Deep and check History, then start another session. No account or website should be required.
- On the smallest and largest supported screens, rotate with the keyboard open and the largest text size. Check Start, duration, Pause, Resume and Save remain reachable. Type a long task with a duration, leave Today, terminate and reopen. The complete draft and typed duration should return.
- With VoiceOver, complete the same flow, adjust the duration, review a session and navigate History. Check the spoken timer value, page counts in My growth, restore preview and error focus. With grayscale and Differentiate Without Color, select a subject and verify the count and filled petals. In the heatmap, swipe up and down with VoiceOver to skip empty hours. Confirm that the weekday, hour, time total and session list agree. Verify bar heights in grayscale. Repeat with Reduce Motion and Increase Contrast.
- Background the app with a note visible and check the switcher cover. Lock and unlock during a session. Verify the deadline, generic notification and Lock Screen content. Confirm a widget shows names only after opt-in.
- Export a full journal, change a task, cancel a restore, then confirm a restore. Check that the canceled operation preserved edits and the confirmed restore clears drafts, alerts, widget title consent and planning connections. Reimport a CSV twice and check for duplicates. Erase the test journal and relaunch.
- Verify Screen Time release on pause and expiry on signed hardware. Check the app remains useful after revocation. Review the App Store privacy answers, support and privacy URLs, screenshots, age rating and accessibility claims against the candidate before submission.

## Recovery checks on a disposable simulator

Use only a synthetic test journal. Export a full JSON backup to Files, stop Deep and use a truncated journal fixture in the test app container. Verify that reopening offers Recovery options and that saving the damaged file leaves it byte-for-byte unchanged. Cancel replacement and relaunch. Then confirm replacement using the full backup and verify its task count, restored timer and hidden widget titles. Repeat with a higher journal version and check that Deep suggests updating and offers no replacement action.

## Lock Screen privacy

With widget names enabled, start a task with a distinctive test title. Lock the phone and verify that the rectangular widget and Live Activity show a generic countdown. Check the title is available on the unlocked Home Screen. Disable names, then pause, resume and finish a session. Confirm that the previous name stays hidden. WidgetKit controls refresh timing. In an isolated test App Group, verify that pickup-widget.json contains no title, note or resume identifier and that pickup-details.json has complete file protection. Erase the journal and confirm that the details file is removed.

## iPhone connections

Check the Today shortcut with a fresh install. Verify there is no system prompt until a connection is chosen. Run a one-minute timer with notifications enabled in the foreground and another with the screen locked. Pause beyond the original end time, resume and extend. Only the new deadline should trigger an alert. Revoke notifications in Settings and confirm Deep shows the problem without stopping the timer.

Before connecting the agenda, use Add to Calendar from a planned task. Check the title, duration and alert, cancel once, then save a single event in a disposable calendar. Check for duplicates and verify that no checklist, pickup note or reflection appears. Connect Calendar and verify the event in Plan. Verify a test Reminders list syncs changes in both directions and stops syncing after disconnect.

## Pre-pilot automation

The Personal workflow runs the core suite on macOS, checks the encrypted
round trip actually ran, then compiles the unsigned arm64 application. The
simulator regression workflow uses synthetic journals and isolated simulator
devices. It exercises erasure and relaunch, timer alert routing, Insights,
draft recovery and accessible controls on compact and large iPhones.

For a manual durability check, use an encrypted export with synthetic data,
review counts and cancel, then try a wrong password. Verify that the live
journal is unchanged. The long-history test uses 10,000 sessions and compares
the exact restored entries, duration totals and timer state. Hardware memory
pressure, background delivery, VoiceOver gestures and energy usage still
require a physical device.
