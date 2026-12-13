import Foundation

/// Moves saved settings from one defaults domain to another, once. The app changed its
/// bundle identifier to the Imperator naming, and a new identifier is a new, empty
/// defaults domain: without this the display time and the read position would reset.
public enum SettingsMigration {
    /// Copies each key that `old` holds and `new` does not, then records that it ran so
    /// a later launch never copies a stale value over a newer one. Returns the keys it
    /// copied. A key the new domain already holds is left alone.
    @discardableResult
    public static func run(
        from old: UserDefaults,
        to new: UserDefaults,
        keys: [String],
        doneKey: String
    ) -> [String] {
        guard !new.bool(forKey: doneKey) else { return [] }
        var copied: [String] = []
        for key in keys {
            guard new.object(forKey: key) == nil, let value = old.object(forKey: key) else { continue }
            new.set(value, forKey: key)
            copied.append(key)
        }
        new.set(true, forKey: doneKey)
        return copied
    }
}
