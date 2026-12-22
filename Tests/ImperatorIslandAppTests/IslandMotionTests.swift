import Testing

@testable import ImperatorIslandApp

@Suite("Island motion")
struct IslandMotionTests {
    @Test("With Reduce Motion a released row takes the short fade, not the spring")
    func swipeFollowsReduceMotion() {
        #expect(IslandMotion.swipe(reduceMotion: true) == IslandMotion.reduceMotion)
        #expect(IslandMotion.swipe(reduceMotion: false) == IslandMotion.swipeSpring)
    }
}
