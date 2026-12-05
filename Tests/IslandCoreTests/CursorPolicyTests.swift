import Testing
@testable import IslandCore

@Suite("Cursor policy")
struct CursorPolicyTests {

    @Test("A cursor above the store is pulled back to the newest row")
    func cursorAboveStoreIsClamped() {
        #expect(CursorPolicy.clamp(900, newest: 120) == 120)
    }

    @Test("An empty store means zero, not the stored value")
    func emptyStoreMeansZero() {
        #expect(CursorPolicy.clamp(500, newest: nil) == 0)
        #expect(CursorPolicy.clamp(500, newest: 0) == 0)
        #expect(CursorPolicy.resume(stored: 500, newest: 0) == 0)
    }

    @Test("A negative cursor is zero")
    func negativeCursorIsZero() {
        #expect(CursorPolicy.clamp(-7, newest: 40) == 0)
    }

    @Test("A first run starts at the newest row")
    func firstRunStartsAtNewest() {
        #expect(CursorPolicy.resume(stored: nil, newest: 812) == 812)
    }

    @Test("A stored cursor resumes exactly, so seen rows stay seen")
    func storedCursorResumes() {
        #expect(CursorPolicy.resume(stored: 998, newest: 1000) == 998)
        #expect(CursorPolicy.resume(stored: 1000, newest: 1000) == 1000)
    }

    @Test("A long gap replays at most twenty rows")
    func longGapReplaysTwenty() {
        #expect(CursorPolicy.resume(stored: 100, newest: 1000) == 980)
    }

    @Test("A stored cursor past the newest row is clamped")
    func storedCursorPastNewestIsClamped() {
        #expect(CursorPolicy.resume(stored: 2000, newest: 1000) == 1000)
    }
}
