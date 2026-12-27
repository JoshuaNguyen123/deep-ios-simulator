import AppIntents
import Foundation

/// The app and the widget extension both compile these intents, but iOS always
/// runs them in the app's process, where DeepApp connects them to the journal.
@MainActor
enum FocusCommands {
    static var handler: ((FocusCommand, _ session: String?) async throws -> String)?

    static func run(_ command: FocusCommand, session: String? = nil) async throws -> IntentDialog {
        guard let handler else { throw FocusCommandIssue.unavailable }
        let reply = try await handler(command, session)
        return IntentDialog("\(reply)")
    }
}

extension FocusCommandIssue: CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "\(message)" }
}

// The journal is encrypted while the iPhone is locked, so every intent asks
// iOS to unlock it first.

struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let description = IntentDescription("Starts a focus session with a task you name, or with your next task.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Task", description: "Leave empty to start your next task.")
    var task: String?

    @Parameter(title: "Minutes", description: "Leave empty to use the task’s own length.")
    var minutes: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Focus on \(\.$task) for \(\.$minutes) minutes")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await FocusCommands.run(.start(title: task, minutes: minutes)))
    }
}

struct PauseFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Pause Focus"
    static let description = IntentDescription("Pauses the running focus session.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await FocusCommands.run(.pause))
    }
}

struct ResumeFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Resume Focus"
    static let description = IntentDescription("Resumes the paused focus session.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await FocusCommands.run(.resume))
    }
}

struct ExtendFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Add 5 Minutes to Focus"
    static let description = IntentDescription("Adds 5 minutes to the current focus session.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await FocusCommands.run(.extend))
    }
}

struct FinishFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Finish Focus"
    static let description = IntentDescription("Ends the current focus session and opens it to save.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: try await FocusCommands.run(.finish))
    }
}

/// The Live Activity's own buttons. Each one belongs to the session it is
/// shown for, so it stays out of Shortcuts, where only the actions above appear.
struct ActivityButtonIntent: LiveActivityIntent {
    enum Action: String { case pause, resume, extend }

    static let title: LocalizedStringResource = "Change Focus Session"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Action") var action: String
    @Parameter(title: "Session") var session: String

    init() {}

    init(_ action: Action, session: String) {
        self.action = action.rawValue
        self.session = session
    }

    func perform() async throws -> some IntentResult {
        let command: FocusCommand
        switch Action(rawValue: action) {
        case .pause: command = .pause
        case .resume: command = .resume
        case .extend: command = .extend
        case nil: throw FocusCommandIssue.unavailable
        }
        _ = try await FocusCommands.run(command, session: session)
        return .result()
    }
}
