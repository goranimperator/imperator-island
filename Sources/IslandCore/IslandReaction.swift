/// What a change in the queue asks of the island's window, from what is on screen now.
public enum IslandReaction: Equatable, Sendable {
    /// Nothing is left to show.
    case close
    /// The user sent it away and it is on its way out. A row that leaves the queue
    /// meanwhile, which is what a click on the sender's own window causes, must not bring
    /// it back.
    case ignore
    /// The island comes up from nothing. A banner that arrives while the last one is still
    /// on its way out does too, and takes its place.
    case present
    /// What is on screen changes shape where it is: a banner opens into the list, the list
    /// gets another height, or an arrival turns the empty list into a banner. `revived` when
    /// the list was opened while the island was on its way out: that had faded towards
    /// nothing and has to come back to full size and strength.
    case morph(revived: Bool)

    /// An expanded list with no rows is still something to show: the menu bar gesture opens
    /// it whether or not a notification is waiting.
    public init(phase: IslandQueue.Phase, hasItem: Bool, isVisible: Bool, isClosing: Bool, isDismissing: Bool) {
        guard phase == .expanded || (phase == .collapsed && hasItem) else {
            self = .close
            return
        }
        if isClosing, isDismissing {
            self = .ignore
        } else if isVisible, phase == .expanded || !isClosing {
            self = .morph(revived: isClosing)
        } else {
            self = .present
        }
    }
}
