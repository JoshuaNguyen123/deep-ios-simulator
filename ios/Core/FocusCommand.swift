import Foundation

/// What Siri, Shortcuts, the Action button and the Live Activity can ask of
/// the timer. The journal alone decides what each one does.
enum FocusCommand: Equatable {
    case start(title: String?, minutes: Int?)
    case pause, resume, extend, finish
}

enum FocusCommandIssue: LocalizedError, Equatable {
    case noSession, replaced, needsReview, invalidMinutes, atLimit, unavailable

    // Siri reads these aloud, so none of them carries a task name.
    var message: String {
        switch self {
        case .noSession: return "There’s no focus session right now."
        case .replaced: return "That focus session is no longer open."
        case .needsReview: return "Your last session is ready to save. Open Deep to save it first."
        case .invalidMinutes: return "Choose between 1 and 720 minutes."
        case .atLimit: return "This session is already at its longest length."
        case .unavailable: return "Deep couldn’t change your session. Open Deep and try again."
        }
    }

    var errorDescription: String? { message }
}
