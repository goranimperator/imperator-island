import Foundation
import Testing

@testable import IslandCore

@Suite("Process runner")
struct ProcessRunnerTests {
    @Test("A tool that finishes returns its output and status")
    func finishes() async {
        let result = await ProcessRunner.run("/bin/echo", ["ready"])
        #expect(result.status == 0)
        #expect(result.output.trimmingCharacters(in: .whitespacesAndNewlines) == "ready")
    }

    @Test("A missing tool is reported, not waited for")
    func missingTool() async {
        #expect(await ProcessRunner.run("/no/such/tool", []).status == -1)
    }

    @Test("A tool that hangs is ended when the time is up")
    func hangs() async {
        let start = SuspendingClock.now
        let result = await ProcessRunner.run("/bin/sleep", ["30"], timeout: .milliseconds(300))
        #expect(result.status == ProcessRunner.timedOut)
        #expect(start.duration(to: .now) < .seconds(5))
    }

    @Test("A tool that does not listen to that is killed two seconds later")
    func ignoresTheFirstSignal() async {
        let start = SuspendingClock.now
        // A second, so that a slow Mac has set the trap by then.
        let result = await ProcessRunner.run("/bin/sh", ["-c", "trap '' TERM; exec sleep 30"], timeout: .seconds(1))
        #expect(result.status == ProcessRunner.timedOut)
        #expect(start.duration(to: .now) > .seconds(3))
        #expect(start.duration(to: .now) < .seconds(8))
    }

    @Test("More output than a pipe holds arrives whole")
    func longOutput() async {
        let result = await ProcessRunner.run("/usr/bin/seq", ["1", "20000"])
        #expect(result.status == 0)
        #expect(result.output.utf8.count == 108_894)
        #expect(result.output.hasSuffix("19999\n20000\n"))
    }

    @Test("A waiting tool holds no thread")
    func holdsNoThread() async {
        // More tools at once than there are threads for tasks: in turn they would take seconds.
        let tools = 4 * ProcessInfo.processInfo.activeProcessorCount
        let start = SuspendingClock.now
        await withTaskGroup(of: Int32.self) { group in
            for _ in 0..<tools { group.addTask { await ProcessRunner.run("/bin/sleep", ["1"]).status } }
            for await status in group { #expect(status == 0) }
        }
        #expect(start.duration(to: .now) < .seconds(3))
    }
}
