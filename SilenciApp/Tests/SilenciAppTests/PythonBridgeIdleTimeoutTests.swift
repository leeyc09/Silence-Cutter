import XCTest
@testable import SilenciApp

/// Regression tests for the idle-watchdog fix in `PythonBridge.call()`.
///
/// Before this fix, a long-running call (e.g. `analyze` on a multi-hour video)
/// was killed by a flat wall-clock timeout regardless of progress. These tests
/// cover the extracted `isIdleExpired` predicate directly, so they run in
/// milliseconds without spinning up the Python subprocess.
final class PythonBridgeIdleTimeoutTests: XCTestCase {

    func testNotExpiredShortlyAfterActivity() {
        let now = Date()
        let lastActivity = now.addingTimeInterval(-5)
        XCTAssertFalse(PythonBridge.isIdleExpired(lastActivityAt: lastActivity, now: now, timeout: 600))
    }

    func testNotExpiredJustBeforeTimeoutBoundary() {
        let now = Date()
        let lastActivity = now.addingTimeInterval(-599)
        XCTAssertFalse(PythonBridge.isIdleExpired(lastActivityAt: lastActivity, now: now, timeout: 600))
    }

    func testExpiredAtTimeoutBoundary() {
        let now = Date()
        let lastActivity = now.addingTimeInterval(-600)
        XCTAssertTrue(PythonBridge.isIdleExpired(lastActivityAt: lastActivity, now: now, timeout: 600))
    }

    func testExpiredWellPastTimeout() {
        let now = Date()
        let lastActivity = now.addingTimeInterval(-3600)
        XCTAssertTrue(PythonBridge.isIdleExpired(lastActivityAt: lastActivity, now: now, timeout: 600))
    }

    /// The actual bug this PR fixes: a long-running analysis that keeps emitting
    /// progress notifications should never expire, no matter how much total time
    /// elapses, as long as no single gap between notifications exceeds `timeout`.
    /// Simulates 20 progress notifications spaced 100s apart (2000s total —
    /// well past the old flat 600s cutoff) and asserts the watchdog never fires.
    func testPeriodicProgressPreventsExpiryPastOldFlatCutoff() {
        var lastActivity = Date()
        let timeout: TimeInterval = 600

        for _ in 0..<20 {
            let now = lastActivity.addingTimeInterval(100)
            XCTAssertFalse(
                PythonBridge.isIdleExpired(lastActivityAt: lastActivity, now: now, timeout: timeout),
                "watchdog should not fire while progress keeps arriving within the timeout window"
            )
            lastActivity = now // each notification resets the clock, mirroring handleResponse
        }
    }

    /// Conversely: if progress genuinely stops (a real hang), the watchdog must
    /// still fire — this isn't a no-op change, it preserves the original safety net.
    func testGenuineStallStillExpires() {
        let lastActivity = Date()
        let now = lastActivity.addingTimeInterval(650) // no activity for 650s > 600s timeout
        XCTAssertTrue(PythonBridge.isIdleExpired(lastActivityAt: lastActivity, now: now, timeout: 600))
    }
}
