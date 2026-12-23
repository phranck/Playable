import Foundation

/// Remembers announced starts, because anybody can report a running broadcast again and again.
struct AnnouncementHistory {
    /// Key of the starts in the App Group.
    private static let storeKey = "AnnouncedStarts"
    /// A start this soon after the last one belongs to the same broadcast.
    private static let interval: TimeInterval = 30 * 60

    /// Marks a push that was compared with the history, so that the open Mac app does not compare it again.
    static let checkedKey = "checkedForRepeats"

    /// Defaults of the App Group. Without them nothing counts as repeated.
    let defaults: UserDefaults?

    /**
     Adds a start.
     - Parameters:
       - registrations: Every known registration of the podcast that went on air. One announced earlier covers all of them.
       - state: Phase it reached.
       - date: Time of the announcement.
     - Returns: Whether the same start was already announced a short time ago.
     */
    func record(_ registrations: [String], state: String, at date: Date = Date()) -> Bool {
        let stored = defaults?.dictionary(forKey: Self.storeKey) as? [String: Date] ?? [:]
        var starts = stored.filter { abs(date.timeIntervalSince($0.value)) < Self.interval }
        let missing = registrations.map { $0 + "." + state }.filter { starts[$0] == nil }
        let repeated = missing.count < registrations.count
        guard !missing.isEmpty else { return repeated }
        for key in missing { starts[key] = date }
        defaults?.set(starts, forKey: Self.storeKey)
        return repeated
    }
}
