# A day in Deep

## Journey review

Reviewed the existing iPhone captures from the first-session and Insights tests and traced their SwiftUI actions through Journal. The screenshots use simulated work and ratings.

1. **Start** — Today presented a disabled start button until a task was named. Free focus now starts a standard, editable task from a fresh journal with one tap. Entering a title still accepts a duration suffix and Go. The primary action for returning users keeps the existing task and pickup note.
2. **Plan** — A task’s start action was behind the options menu and details. Play now starts a Today task directly. Open tasks show their combined estimate, with an explicit first task and a Make first menu action. Reordering tomorrow leaves today's selection alone. Later stays unscheduled.
3. **Work** — Preserve the timer, single pause control, optional clock and progress arc. A single local landscape changes light with the time of day. The ridge recedes on pause. There is no looping animation or additional per-second schedule. With large text, Pause and Resume share a fixed position above the ridge. Longer content scrolls separately. The mountain stays hidden in landscape.
4. **Review** — The old review opened as a plain form. The new header shows the actual time and identifies a reached timer target separately from finishing a task. Save keeps a task open. Make this first tomorrow moves it and its pickup note without a notification. A reminder remains a separate opt-in. Finish task closes the work.
5. **Return** — Saved time on Today gives immediate feedback and a path to tomorrow's plan. History summarizes active days and the highest total, and links to Insights. As patterns develop, test a recurring two-hour window on any three of seven days. No lost streaks or automatic alerts.

## Reading the data

- Today and History credit saved time to the local start date. Heatmap cells instead describe time across the clock. The dial counts starts in quarter-hour bins. Select a window to compare whole sessions with other times, and inspect the underlying entries. These are descriptive comparisons. A user's schedule and mix of tasks can explain differences.
- Suggestions require five sessions and three distinct qualifying days. One long session cannot dominate a regular habit. Comparisons require three measured values on each side. Missing mood, pause or interruption data stays missing. Off-task comparisons count tracked sessions of at least five minutes with a reported minute in selected apps. No reported minute cannot rule out short visits.
- A trial begins with the next full window, uses its original time zone and compares seven local dates with the seven before them. Ending a trial keeps session history. An overnight window belongs to its opening date.
- Everything here uses the local journal. No new account, background polling, remote event collection or permissions. Picking apps for Screen Time is independent and optional.

## Product targets for a consented pilot

Recruit first-time participants for eight local calendar days and separately observe returning users. Collect only stopwatch times and counts from volunteered diaries. Do not record task names, notes, app selections or mood. Report denominators, withdrawals and missing follow-ups. Compare to a baseline using the same protocol. These are targets, not results.

| Measure | Definition | Initial target |
| --- | --- | --- |
| Time to focus | Median elapsed from tappable Today to a running timer, including deciding and typing. Report new and returning separately, plus cold launch separately. | ≤5 seconds per group |
| Task completion | Named tasks planned for a day and marked complete by its end, divided by all named tasks planned at that day's start. Exclude Free focus and days without a plan. | ≥60% |
| Repeat sessions | Participants saving another session of at least five minutes within 24 hours of their first such session, divided by those with a first such session and a full observation window. | ≥40% |
| Day-seven return | New participants saving a session of at least five minutes on local day 7, where first launch is day 0. Include non-starters in the enrolled cohort. | ≥25% |

## Verification

Follow the [iPhone release checks](Release/README.md) before distribution.

Use the package tests for time boundaries, sparse data, note persistence, selection, migration and stale events. Run the iPhone simulator workflow for iOS 18 on a compact dark phone and iOS 26 on a larger light phone. The Insights artifact includes the first start, pickup, review, Plan, History, comparison, experiment and accessibility-size flows. The ready-to-timer log includes XCTest interaction overhead and excludes launch and human decision time. It is a regression signal only.

Manually verify VoiceOver order and adjustment, Switch Control, Reduce Motion, Increase Contrast, haptics and real Screen Time delivery on signed hardware. Check energy use with Instruments over a full session. Screenshots cannot certify those properties or measure retention.

## Keeping a journal private

Open **History → Data & privacy** for the privacy policy, title visibility, file export and journal deletion. Export all dates as JSON or save sessions as CSV. Both files contain readable personal data. Choose **Restore from file** on the privacy screen and select a full Deep for iPhone JSON backup to replace the local journal after review. A restored timer is paused at the export time. A full restore clears recovery drafts and notification schedules, disconnects Calendar and Reminders, and hides widget task names. Reconnect or show names again by choice. A sessions CSV adds missing sessions and leaves existing tasks and history in place. Use the separate desktop import to merge desktop backups. Finish or discard any active timer before erasing the journal. Erasure disconnects planning accounts, cancels scheduled Deep reminders, and clears saved tasks, entries and drafts. It leaves original Apple Reminders, device backups and previously exported files. Save a built-in landscape to remove a selected photo. Clear any Screen Time selection separately in App blocking.

### Recovering interrupted work

Notes, reflections and mood edits are stored in a protected draft file on the iPhone. Reopening a review on the same day also recovers the choice to put the task first tomorrow. Reminder requests still require an explicit save. Use Back to discard an unsaved History edit.

Deep checks exported files with its restore reader. If a warning appears, keep the original journal. A reference copy may exceed the import limit or omit sessions on restore. A full JSON export preserves the task links and timer that a CSV leaves out.

If the journal is unavailable, unlock the phone and try again. Install an update if Deep reports a different journal version. For damaged data, open **Recovery options** to save the original file privately in Files. Choose a full Deep for iPhone JSON backup and review its date and counts. Confirming replacement discards the damaged file and previous drafts. Cancel to keep the original in place.

## Using iPhone notifications, Calendar and Reminders

In the native iPhone app, open **Today → Alerts, Calendar and Reminders**. Each connection is optional. You can start a timer without granting access.

- **Notify when finished** schedules an on-device alert for the end of a running timer. Pause cancels it. Resume and Add 5 minutes update its deadline. Check Notification settings if banners or sounds are off. Silent mode and Focus may limit delivery.
- **Connect Calendar** shows upcoming events in Plan. For a separate event, open a task’s options in Plan, choose **Add to Calendar**, then review the proposed title, time, calendar and alert in Apple’s editor. The editor works independently of the agenda connection. Saving creates a copy. Changing a timer or erasing Deep’s journal leaves that event alone.
- **Choose a list** connects Apple Reminders. Use a private list if task names are sensitive. Open tasks synchronize when Deep runs. Disconnecting keeps existing copies in both apps.

The Home Screen website has a separate journal and uses Calendar file export and the iPhone share sheet. The native app’s permission switches do not apply to the website.

## Siri, Shortcuts and Spotlight

Say "Start focusing in Deep", "Pause Deep", "Resume Deep", "Add 5 minutes in Deep" or "Finish my focus session in Deep". The same five actions appear in Spotlight, in the Shortcuts app and as Action button choices, with nothing to set up. In a shortcut, **Start Focus** also takes a task and a number of minutes. A name that matches an open task starts that task; a new name adds it to today and understands the typed shorthand, such as "Essay outline #History 45m". Without a name, Deep starts the next task on Today.

Siri's replies never include a task name. A command can't replace a session that is already open, and the iPhone has to be unlocked.

## Following a session away from Deep

These interfaces belong to the full native app and the TestFlight build. The [Personal Team build](Personal/README.md) has local alerts, the Live Activity, Start Focus and the Control Center button. It omits the **Home Screen** pickup and timer widgets below.

- **Start Focus** — Add the small Start Focus widget to the Home Screen or the round one to the Lock Screen, or hold Deep’s icon and choose **Start Focus**. Each starts the next task on Today, or returns to the session that is already open. They show nothing from the journal.
- **Home Screen** — Add the small or medium **Pick up where you left off** widget. It offers a shortcut to the most recent unfinished task or the current timer. The small **Focus timer** widget opens the timer without starting a new one.

- **Lock Screen** — Allow Live Activities for Deep, then start a session on the iPhone. The live countdown appears automatically when iOS allows it. **Pause**, **Resume** and **+5 min** work right there and in the expanded Dynamic Island. iOS unlocks the iPhone first, because the journal is encrypted while it is locked. For a pinned rectangular timer, customize the Lock Screen and choose Deep › Focus timer.
- **Control Center** — On iOS 18 or newer, add Deep › Start Focus to Control Center, the Lock Screen's corner buttons or the Action button. It opens Deep and starts your next task.
- **StandBy** — With StandBy enabled, charge the locked iPhone on its side. In the widget view, touch and hold a stack, then add Deep › Focus timer. The same small widget works on the Home Screen. iOS can also expand the active Live Activity in StandBy.
- **Apple Watch** — On a watchOS 11 or newer Watch paired to an iPhone running iOS 18 or newer, allow Live Activities in the Smart Stack settings. Open the Smart Stack during an iPhone session. The compact view mirrors the iPhone timer. Controls remain on iPhone. No separate Watch app is needed.
- **Privacy and timing** — Task titles are hidden by default. Home Screen names require opt-in and use the system’s sensitive content treatment. Notes, reflections and ratings are excluded from widget snapshots. Live Activities, Lock Screen timers and notification text use generic labels. Tapping the pinned timer opens the current session or Today without starting work. iOS schedules widget refreshes, so a state change can take a moment to arrive. The running countdown uses a deadline and a system timer. It needs no per-second background updates.

The display layout tests render the SwiftUI views with example times. Validate actual presentation on locked and charging hardware and a paired Watch. Check foreground and background expiry, pausing, resuming, adding five minutes, saving, privacy redaction and StandBy night mode. Include a session over one hour and a long title.

### Swiping and removing a task

Swipe horizontally across the main content to move between Today, Focus and History.
In Plan, swipe the background to change days, or swipe left on a task to expose Delete.
The leading edge stays available for Back. The ellipsis menu has the same Delete task
action. Deletion requires confirmation and a successful local write triggers haptics.
If this is the current task, confirmation stops its timer and discards unsaved progress.
Already saved sessions remain in History. Calendar events and linked Apple Reminders
stay in their original apps. Local reminder exclusions prevent immediate reimport.
