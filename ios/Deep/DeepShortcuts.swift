import AppIntents

/// Ready-made shortcuts: Siri phrases, Spotlight results and Action button
/// choices that work as soon as Deep is installed.
struct DeepShortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .grayGreen

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartFocusIntent(),
                    phrases: ["Start focusing in \(.applicationName)",
                              "Start a focus session in \(.applicationName)",
                              "Start \(.applicationName)",
                              "Focus with \(.applicationName)"],
                    shortTitle: "Start Focus", systemImageName: "play.fill")
        AppShortcut(intent: PauseFocusIntent(),
                    phrases: ["Pause \(.applicationName)", "Pause my focus session in \(.applicationName)"],
                    shortTitle: "Pause", systemImageName: "pause.fill")
        AppShortcut(intent: ResumeFocusIntent(),
                    phrases: ["Resume \(.applicationName)", "Resume my focus session in \(.applicationName)"],
                    shortTitle: "Resume", systemImageName: "playpause.fill")
        AppShortcut(intent: ExtendFocusIntent(),
                    phrases: ["Add 5 minutes in \(.applicationName)", "Extend my focus session in \(.applicationName)"],
                    shortTitle: "Add 5 Minutes", systemImageName: "plus.circle.fill")
        AppShortcut(intent: FinishFocusIntent(),
                    phrases: ["Finish my focus session in \(.applicationName)", "Finish \(.applicationName)"],
                    shortTitle: "Finish", systemImageName: "checkmark.circle.fill")
    }
}
