import AppKit
import XCTest
@testable import NotifyCore

final class IslandLayoutTests: XCTestCase {

    func testWidthGrowsWithText() {
        let short = IslandLayout.collapsedWidth(title: "Done", projectName: "app")
        let long = IslandLayout.collapsedWidth(
            title: "Task complete",
            projectName: "imperator-claudius"
        )
        XCTAssertGreaterThan(long, short)
        XCTAssertGreaterThanOrEqual(short, IslandLayout.collapsedMinWidth)
    }

    func testWidthIsClampedToTheMaximum() {
        let huge = IslandLayout.collapsedWidth(
            title: String(repeating: "long ", count: 60),
            projectName: String(repeating: "project ", count: 30)
        )
        XCTAssertEqual(huge, IslandLayout.collapsedMaxWidth)
    }

    /// The whole point of the measurement: both labels must fit without truncation
    /// for the two real world cases.
    func testRealWorldLabelsFitWithoutTruncation() {
        let cases = [
            ("Task complete", "demo-project"),
            ("Allow Bash?", "demo-project"),
            ("Allow AskUserQuestion?", "imperator-claudius")
        ]
        for (title, project) in cases {
            let width = IslandLayout.collapsedWidth(title: title, projectName: project)
            let titleWidth = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width
            let projectWidth = (project as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11)]).width
            let needed = ceil(titleWidth + projectWidth)
            XCTAssertGreaterThan(width, needed, "\(title) / \(project) would truncate")
            XCTAssertLessThan(width, IslandLayout.collapsedMaxWidth, "\(title) hit the clamp")
        }
    }

    func testExpandedWidthIsNeverNarrowerThanCollapsed() {
        XCTAssertGreaterThanOrEqual(IslandLayout.expandedWidth(collapsedWidth: 200), 200)
        XCTAssertEqual(IslandLayout.expandedWidth(collapsedWidth: 120), IslandLayout.expandedMinWidth)
    }
}
