import XCTest
@testable import Exeunt

final class CloseEvidenceTests: XCTestCase {
    func testYellowButtonNeverQuitsWhenWindowListDisappears() {
        for lifetime in [WindowLifetime.minimized, .alive, .destroyed, .unknown] {
            XCTAssertFalse(CloseEvidence(intent: .minimize, originalWindows: [lifetime], remainingWindowCount: 0).confirmsLastWindowClosed)
        }
    }

    func testHiddenOrTemporarilyUnlistedWindowDoesNotQuit() {
        XCTAssertFalse(CloseEvidence(intent: .other, originalWindows: [.alive], remainingWindowCount: 0).confirmsLastWindowClosed)
        XCTAssertFalse(CloseEvidence(intent: .closeButton, originalWindows: [.alive], remainingWindowCount: 0).confirmsLastWindowClosed)
    }

    func testClosingOneDocumentKeepsAnotherMinimizedDocument() {
        XCTAssertFalse(CloseEvidence(intent: .closeButton, originalWindows: [.destroyed, .minimized], remainingWindowCount: 0).confirmsLastWindowClosed)
    }

    func testMinimizeDuringDelayedCloseCheckPreventsQuit() {
        XCTAssertFalse(CloseEvidence(intent: .closeShortcut, originalWindows: [.minimized], remainingWindowCount: 0).confirmsLastWindowClosed)
    }

    func testAllExplicitClosePathsQuitAfterLastWindowDies() {
        for intent in [CloseIntent.closeButton, .closeMenuItem, .closeShortcut, .windowDestroyed] {
            XCTAssertTrue(CloseEvidence(intent: intent, originalWindows: [.destroyed], remainingWindowCount: 0).confirmsLastWindowClosed)
        }
    }

    func testReadFailuresDoNotBecomeDestruction() {
        XCTAssertFalse(CloseEvidence(intent: .closeButton, originalWindows: [.unknown], remainingWindowCount: 0).confirmsLastWindowClosed)
        XCTAssertFalse(CloseEvidence(intent: .closeButton, originalWindows: [.destroyed], remainingWindowCount: nil).confirmsLastWindowClosed)
    }

    func testDestroyingATabOrControlDoesNotQuitAnExistingWindow() {
        XCTAssertFalse(CloseEvidence(intent: .windowDestroyed, originalWindows: [.alive], remainingWindowCount: 1).confirmsLastWindowClosed)
        XCTAssertFalse(CloseEvidence(intent: .windowDestroyed, originalWindows: [.destroyed, .minimized], remainingWindowCount: 0).confirmsLastWindowClosed)
    }

    func testRemainingAndReplacementWindowsPreventQuit() {
        XCTAssertFalse(CloseEvidence(intent: .closeShortcut, originalWindows: [.destroyed], remainingWindowCount: 1).confirmsLastWindowClosed)
        XCTAssertFalse(CloseEvidence(intent: .closeShortcut, originalWindows: [], remainingWindowCount: 0).confirmsLastWindowClosed)
    }
}
