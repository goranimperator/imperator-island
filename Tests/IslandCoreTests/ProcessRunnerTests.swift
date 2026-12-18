import Foundation
import Testing

@testable import IslandCore

@Suite("Process runner")
struct ProcessRunnerTests {
    @Test("A tool that finishes returns its output and status")
    func finishes() {
        let result = ProcessRunner.run("/bin/echo", ["ready"])
        #expect(result.status == 0)
        #expect(result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "ready")
    }

    @Test("A missing tool is reported, not waited for")
    func missingTool() {
        #expect(ProcessRunner.run("/no/such/tool", []).status == -1)
    }

    @Test("A tool that hangs is ended when the time is up")
    func hangs() {
        let start = Date.now
        let result = ProcessRunner.run("/bin/sleep", ["30"], timeout: 0.3)
        #expect(result.status == ProcessRunner.timedOut)
        #expect(Date.now.timeIntervalSince(start) < 5)
    }
}
