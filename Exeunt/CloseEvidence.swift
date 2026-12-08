import Foundation

enum WindowLifetime: Equatable {
    case alive, minimized, destroyed, unknown
}

enum CloseIntent: Equatable {
    case closeButton, closeMenuItem, closeShortcut, windowDestroyed, minimize, other

    var requestsClose: Bool {
        switch self {
        case .closeButton, .closeMenuItem, .closeShortcut, .windowDestroyed: return true
        case .minimize, .other: return false
        }
    }
}

struct CloseEvidence {
    let intent: CloseIntent
    let originalWindows: [WindowLifetime]
    let remainingWindowCount: Int?

    var confirmsLastWindowClosed: Bool {
        intent.requestsClose && !originalWindows.isEmpty && remainingWindowCount == 0 &&
        originalWindows.allSatisfy { $0 == .destroyed }
    }
}
