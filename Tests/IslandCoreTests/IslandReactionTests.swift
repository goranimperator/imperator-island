import Testing
@testable import IslandCore

@Suite("What a change asks of the island's window")
struct IslandReactionTests {
    private func reaction(
        _ phase: IslandQueue.Phase, hasItem: Bool = true, isVisible: Bool = true, isClosing: Bool = false, isDismissing: Bool = false
    ) -> IslandReaction {
        IslandReaction(phase: phase, hasItem: hasItem, isVisible: isVisible, isClosing: isClosing, isDismissing: isDismissing)
    }

    @Test("With nothing left to show it goes, also when it is already going")
    func nothingLeft() {
        #expect(reaction(.hidden, hasItem: false) == .close)
        #expect(reaction(.collapsed, hasItem: false) == .close)
        #expect(reaction(.hidden, hasItem: false, isClosing: true, isDismissing: true) == .close)
    }

    @Test("An empty list is something to show")
    func emptyList() {
        #expect(reaction(.expanded, hasItem: false, isVisible: false) == .present)
        #expect(reaction(.expanded, hasItem: false) == .morph(revived: false))
    }

    @Test("What the user sent away does not come back when a row leaves the queue meanwhile")
    func sentAway() {
        #expect(reaction(.collapsed, isClosing: true, isDismissing: true) == .ignore)
        #expect(reaction(.expanded, isClosing: true, isDismissing: true) == .ignore)
    }

    @Test("A new banner comes up from nothing, also when the last is still on its way out")
    func newBanner() {
        #expect(reaction(.collapsed, isVisible: false) == .present)
        #expect(reaction(.collapsed, isClosing: true) == .present)
    }

    @Test("A banner opens into the list where it is, and an arrival turns the empty list into a banner")
    func changesShapeInPlace() {
        #expect(reaction(.expanded) == .morph(revived: false))
        #expect(reaction(.collapsed) == .morph(revived: false))
    }

    @Test("A list opened while the island is on its way out brings it back")
    func revived() {
        #expect(reaction(.expanded, isClosing: true) == .morph(revived: true))
    }
}
