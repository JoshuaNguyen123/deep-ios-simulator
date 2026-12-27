# Focus app blocking

Open the shield on Today or Focus before a session, or choose **Session options → App blocking** while the timer runs. Allow individual Screen Time access, choose apps in Apple’s picker, and save. Expand **Apps**, **Categories** or **Websites** to review the selection. Deep stores the opaque selection tokens in local preferences. Apple renders their names and icons. Pausing releases the shields, resuming reapplies them, and finishing early releases them before session review. Turning off **Block during focus** keeps the selection for later.

After relaunch, Deep checks a saved grant when a running session needs it. A pause or finish can still release the selection during that check. If you revoked access, open **App blocking** to reconnect and choose apps again. [Apple’s authorization lifecycle](https://developer.apple.com/documentation/familycontrols/authorizationcenter/authorizationstatus)

## Track off-task time

On iOS 17.4 or later, open **App blocking → Track time**. Allow Screen Time access and choose the apps, categories or websites that you consider off task. Saving a nonempty selection enables tracking. If you already block a selection, switching to **Track time** makes it available immediately. Turn off **Track during focus** to keep the selection without monitoring it.

Deep uses [Screen Time events](https://developer.apple.com/documentation/deviceactivity/deviceactivityevent/init(applications:categories:webdomains:threshold:includespastactivity:)) for combined usage. iOS can associate apps with related websites. Returning to Deep updates the timer label. Review, History and **Insights → Focus quality → Off-task time** show the minimum reported time. This stays separate from total timer time, pauses and the share card.

The first threshold is one minute. Longer sessions use larger steps after eight minutes. Visits accumulate within each running interval. Pausing, extending the timer or changing the selection starts a new interval with a fresh counter. Only completed milestones carry over. Time before registration and callbacks after the timer expires are excluded. With less than one minute left, a new monitor cannot start. Short visits and delayed reports may be missed. Deep keeps the opaque selection on the device and saves only the confirmed minutes with a session.

On a signed iPhone, start a 25-minute timer with **Track time** selected. Use an unselected app, then a selected app for over two minutes. Return to verify the timer continues, the selected app stays usable and the reported minimum reflects the selected usage. Pause and use that app again. Verify paused usage does not count after resuming. Switch tasks and check that only the first entry carries the minutes. Confirm the period total in Focus quality, revoke access and check that the timer still runs.

## Try the simulator build

A passing pull request or manual **iPhone simulator** workflow uploads **Deep-iPhone-Simulator** from the light-appearance run. Unzip the artifact and its inner `Deep-Simulator.zip`. With a compatible iPhone simulator booted on a Mac, install and open the app from the folder containing `Deep.app`.

```sh
xcrun simctl install booted Deep.app
xcrun simctl launch booted com.example.DeepFocus
```

The manual workflow also offers a compact iOS 18 configuration. Simulator tests cover the permission flow, timer, calendar fitting, session recovery and Screen Time schedule calculation. The monitor suite also checks callbacks and isolation between named settings stores. A signed iPhone provides the final check that another selected app displays Apple’s shield and becomes usable again.

If iOS starts Deep in the background for a Lock Screen button or Siri, Screen Time access can't be checked yet. Pausing and finishing still release blocked apps. After resuming or adding time, blocking follows the new end time once Deep is open again.

## Signing on an iPhone

Set the project build setting `DEEP_BUNDLE_IDENTIFIER` to your registered app identifier. The monitor uses the suffix `.FocusMonitor`. Set the development team for the app and extensions. Register the App Group from `DEEP_APP_GROUP` and enable that group and Family Controls for both Deep and DeepFocusMonitor. Both targets already point to the shared entitlements file. Enable the same App Group for the widget extension (the identifier ending in `.LockScreen`) so its Home Screen widget can read the current pickup. The widget has a separate App Group entitlement. TestFlight and App Store distribution require Apple’s Family Controls distribution approval for the app and its Screen Time extension. [Apple’s distribution instructions](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement)

## Device acceptance

Use a signed build and two ordinary apps, with one selected and one unselected. Ensure other Screen Time rules allow both during the test.

| Exercise | Expected result |
| --- | --- |
| Decline access, then start and finish a session | The focus timer and journal work. Blocking settings explain how to grant access. |
| Start a 1-minute block, open each test app | The selected app shows Apple’s shield. The unselected app opens normally. |
| Leave Deep in the background until the timer expires, then use the phone | The selected app becomes available without reopening Deep. Repeat with a 25-minute block, a locked phone, and a terminated host app. |
| Pause, resume, switch tasks, then finish early | Shields follow the running clock. After switching, a delayed callback for the old block leaves the current block protected. |
| Replace the selection or turn blocking off while running | Only the current selection is shielded. Turning blocking off releases both test apps. The timer continues. |
| Revoke Screen Time permission while a session runs | iOS removes the shields. The timer reports that blocking is off and continues counting. Reauthorize and choose apps again, or turn off **Block during focus**. |
| Start a block that crosses midnight | The shield releases at the focus deadline on the following date. |

Before applying shields, Deep checks that iOS reports a schedule boundary at the focus deadline. It can release at the end of the current interval or at the start of a future interval. iOS delivers monitor callbacks when the device is in use. A foreground timer and reopening Deep also reconcile its named store against the saved session. [Apple’s interval start callback](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor/intervaldidstart(for:)) · [Interval end callback](https://developer.apple.com/documentation/deviceactivity/deviceactivitymonitor/intervaldidend(for:))
