import Observation
import Synchronization
import Testing

@testable import ImperatorIslandApp

@Suite("Open at Login")
struct LaunchAtLoginTests {
    /// macOS as the switch sees it, with nothing registered for real.
    private actor FakeItem: LoginItem {
        private(set) var isEnabled: Bool
        let needsApproval: Bool
        private let refuses: Bool
        private(set) var writes: [Bool] = []

        init(isEnabled: Bool, refuses: Bool = false, needsApproval: Bool = false) {
            self.isEnabled = isEnabled
            self.needsApproval = needsApproval
            self.refuses = refuses
        }

        func set(_ enabled: Bool) throws {
            writes.append(enabled)
            if refuses { throw CancellationError() }
            isEnabled = enabled && !needsApproval
        }
    }

    private final class Flag: Sendable {
        let isUp = Mutex(false)
    }

    private func wait(until isTrue: () async -> Bool) async {
        for _ in 0..<400 where await !isTrue() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test("The switch shows what macOS says without a click")
    func firstValue() async {
        let login = LaunchAtLogin(item: FakeItem(isEnabled: true))
        await wait { login.isEnabled }
        #expect(login.isEnabled)
    }

    @Test("A quick off after an on ends off")
    func quickClicks() async {
        let item = FakeItem(isEnabled: false)
        let login = LaunchAtLogin(item: item)
        login.set(true)
        #expect(login.isEnabled, "the switch follows the click at once")
        login.set(false)
        await wait { await item.writes.count == 2 }
        // Time for a late read to turn it back, if one could.
        try? await Task.sleep(for: .milliseconds(50))
        #expect(await item.writes == [true, false])
        #expect(!login.isEnabled)
    }

    @Test("A read that started before the click does not turn the switch back for a moment")
    func lateRead() async {
        let item = FakeItem(isEnabled: false)
        let login = LaunchAtLogin(item: item)
        // The first read is on its way, and its answer is off.
        login.set(true)
        let turned = Flag()
        withObservationTracking { _ = login.isEnabled } onChange: { turned.isUp.withLock { $0 = true } }
        await wait { await item.isEnabled }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!turned.isUp.withLock { $0 })
        #expect(login.isEnabled)
    }

    @Test("An app that waits for approval is pointed to Login Items, also when macOS answers with an error", arguments: [false, true])
    func approval(refuses: Bool) async {
        var opened = 0
        let login = LaunchAtLogin(item: FakeItem(isEnabled: false, refuses: refuses, needsApproval: true)) { opened += 1 }
        login.set(true)
        await wait { opened > 0 && !login.isEnabled }
        #expect(opened == 1)
        #expect(!login.isEnabled)
    }

    @Test("A registration that macOS refuses turns the switch back")
    func refused() async {
        let item = FakeItem(isEnabled: false, refuses: true)
        let login = LaunchAtLogin(item: item)
        login.set(true)
        await wait { await item.writes == [true] && !login.isEnabled }
        #expect(await item.writes == [true])
        #expect(!login.isEnabled)
    }
}
