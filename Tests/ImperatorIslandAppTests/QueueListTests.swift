import AppKit
import IslandCore
import SwiftUI
import Testing

@testable import ImperatorIslandApp

@Suite("What VoiceOver finds in the list")
struct SpokenRowTests {
    /// Twenty rows, eight of them in view.
    private let model = openList(20)
    private let list: NSHostingView<QueueList>

    init() {
        model.listMaxHeight = IslandLayout.maxListHeight(visibleRows: 8)
        list = NSHostingView(rootView: QueueList(model: model))
        list.frame.size = CGSize(
            width: IslandLayout.bannerWidth + 2 * IslandLayout.listPadding, height: model.listWindowHeight
        )
        // What VoiceOver sets on an app. SwiftUI makes no elements before that.
        _ = NSApplication.shared.perform(
            NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true as NSNumber, with: "AXEnhancedUserInterface"
        )
        list.layoutSubtreeIfNeeded()
    }

    /// Asked through KVC: SwiftUI's elements answer without conforming to `NSAccessibilityProtocol`.
    private func ask(_ element: NSObject, _ question: String) -> Any? {
        element.responds(to: NSSelectorFromString(question)) ? element.value(forKey: question) : nil
    }

    private func label(_ element: NSObject) -> String {
        ask(element, "accessibilityLabel") as? String ?? ""
    }

    /// Every button but Clear all, in the order VoiceOver meets them.
    private var rows: [NSObject] {
        func buttons(under element: NSObject) -> [NSObject] {
            let own = ask(element, "accessibilityRole") as? String == "AXButton" ? [element] : []
            return own + (ask(element, "accessibilityChildren") as? [NSObject] ?? []).flatMap(buttons)
        }
        return buttons(under: list).filter { label($0) != "Clear all" }
    }

    @Test("Every row is there before the list has scrolled, once and in order")
    func everyRow() {
        #expect(rows.map { label($0).components(separatedBy: ", ").prefix(3).joined(separator: ", ") } == (1...20).map { "Mail, Title \($0), Body" })
    }

    @Test("A row below the visible part can be pressed and cleared")
    func rowOutOfView() async throws {
        var opened: [String] = []
        model.onOpen = { opened.append($0.notification.title) }
        let last = try #require(rows.last { label($0).hasPrefix("Mail, Title 20,") })

        _ = last.perform(NSSelectorFromString("accessibilityPerformPress"))
        #expect(opened == ["Title 20"])

        let actions = try #require(ask(last, "accessibilityCustomActions") as? [NSAccessibilityCustomAction])
        _ = try #require(actions.first { $0.name == "Clear" }).handler?()
        // The row leaves a moment later, and later still on a busy Mac.
        for _ in 0..<100 where model.rows.count == 20 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(model.rows.map(\.notification.title) == (1...19).map { "Title \($0)" })
    }
}

@Suite("A click on a row")
struct PressRowTests {
    private let model = openList(2)

    /// What a click on the first row opens.
    private func click() -> [String] {
        var opened: [String] = []
        model.onOpen = { opened.append($0.notification.title) }
        model.pressRow(model.rows[0])
        return opened
    }

    @Test("A closed row opens what it came from")
    func closedRow() {
        #expect(click() == ["Title 1"])
    }

    @Test("An open row closes and opens nothing")
    func openRow() {
        let id = model.rows[0].id
        model.swipeBegan(id)
        model.swipeMoved(id, by: 90, at: 0)
        model.swipeEnded(id)
        let state = model.swipeState(for: id)
        #expect(state.isOpen)
        #expect(click().isEmpty)
        #expect(!state.isOpen && state.reveal == 0)
    }

    @Test("A row on its way out opens nothing")
    func leavingRow() {
        model.swipeAway(model.rows[0].id)
        #expect(click().isEmpty)
    }
}

@Suite("How a clear ends")
struct ClearEndTests {
    /// How often the island is asked to lay itself out again when a clear ends.
    private func layouts(of model: IslandModel, when state: IslandModel.ClearState) -> Int {
        var layouts = 0
        model.onChange = { layouts += 1 }
        model.finishClear(state)
        return layouts
    }

    @Test("An open list is laid out again: it can need room for Try again, and it wants the keyboard back")
    func openList() {
        let model = ImperatorIslandAppTests.openList(1)
        model.clearAll()
        model.showList()
        let height = model.listLayout.height
        #expect(layouts(of: model, when: .failed("no answer")) == 1)
        #expect(model.listLayout.height > height)
        #expect(layouts(of: model, when: .idle) == 1)
    }

    @Test("A list that is closed stays closed")
    func closedList() {
        let model = ImperatorIslandAppTests.openList(1)
        model.clearAll()
        #expect(layouts(of: model, when: .failed("no answer")) == 0)
    }
}
