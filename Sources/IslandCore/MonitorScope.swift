/// Event monitors that exist only while something on screen needs them. A global
/// monitor wakes the app for every matching event anywhere on the Mac, so one left
/// installed while the island is hidden costs a wake per mouse move for nothing.
///
/// The monitors themselves are AppKit's; this only decides when they live, so the rule
/// can be tested without a window server.
public final class MonitorScope {
    private let install: () -> [Any]
    private let remove: (Any) -> Void
    private var tokens: [Any] = []
    public private(set) var isActive = false

    /// `install` adds the monitors and returns their tokens; `remove` takes one away.
    public init(install: @escaping () -> [Any], remove: @escaping (Any) -> Void) {
        self.install = install
        self.remove = remove
    }

    /// How many monitors are installed right now.
    public var count: Int { tokens.count }

    /// Installs the monitors, once. A second call while active changes nothing.
    public func activate() {
        guard !isActive else { return }
        isActive = true
        tokens = install()
    }

    /// Removes every monitor this scope installed. Safe to call when inactive.
    public func deactivate() {
        guard isActive else { return }
        isActive = false
        for token in tokens { remove(token) }
        tokens.removeAll()
    }
}
