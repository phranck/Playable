import Foundation

/// Remembers announced starts, because anybody can report a running broadcast again and again.
struct AnnouncementHistory {
    /// Key of the starts in the App Group.
    private static let storeKey = "AnnouncedStarts"
    /// A start this soon after the last one belongs to the same broadcast.
    private static let interval: TimeInterval = 30 * 60

    /// Defaults of the App Group. Without them nothing counts as repeated.
    let defaults: UserDefaults?

    /**
     Adds a start.
     - Parameters:
       - channelId: Registration that went on air.
       - state: Phase it reached.
       - date: Time of the announcement.
     - Returns: Whether the same start was already announced a short time ago.
     */
    func record(_ channelId: String, state: String, at date: Date = Date()) -> Bool {
        let stored = defaults?.dictionary(forKey: Self.storeKey) as? [String: Date] ?? [:]
        var starts = stored.filter { abs(date.timeIntervalSince($0.value)) < Self.interval }
        let key = channelId + "." + state
        guard starts[key] == nil else { return true }
        starts[key] = date
        defaults?.set(starts, forKey: Self.storeKey)
        return false
    }
}
