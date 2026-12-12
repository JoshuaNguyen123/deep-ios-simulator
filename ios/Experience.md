# A day in Deep

## Journey review

Reviewed the existing iPhone captures from the first-session and Insights tests and traced their SwiftUI actions through Journal. The screenshots use simulated work and ratings.

1. **Start** — Today presented a disabled start button until a task was named. Free focus now starts a standard, editable task from a fresh journal with one tap. Entering a title still accepts a duration suffix and Go. The primary action for returning users keeps the existing task and pickup note.
2. **Plan** — A task’s start action was behind the options menu and details. Play now starts a Today task directly. Open tasks show their combined estimate, with an explicit first task and a Make first menu action. Reordering tomorrow leaves today's selection alone. Later stays unscheduled.
3. **Work** — Preserve the timer, single pause control, optional clock and progress arc. A single local landscape changes light with the time of day. The ridge recedes on pause. There is no looping animation or additional per-second schedule. Large accessibility text and short landscapes give space back to the controls.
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

Use the package tests for time boundaries, sparse data, note persistence, selection, migration and stale events. Run the iPhone simulator workflow for iOS 18 on a compact dark phone and iOS 26 on a larger light phone. The Insights artifact includes the first start, pickup, review, Plan, History, comparison, experiment and accessibility-size flows. The ready-to-timer log includes XCTest interaction overhead and excludes launch and human decision time. It is a regression signal only.

Manually verify VoiceOver order and adjustment, Switch Control, Reduce Motion, Increase Contrast, haptics and real Screen Time delivery on signed hardware. Check energy use with Instruments over a full session. Screenshots cannot certify those properties or measure retention.
