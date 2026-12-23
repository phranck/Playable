import ActivityKit

/// Identifies the card of the playing podcast. Everything is part of the state, because only an update can
/// show another podcast while the app is in the background.
struct PlaybackActivityAttributes: ActivityAttributes {
    typealias ContentState = PlaybackCardState

    /**
     Replaces the content of one card. A card that no longer exists is ignored.
     - Parameters:
       - id: Identifier of the card.
       - content: Complete new content.
     */
    static func update(_ id: String, to content: ActivityContent<ContentState>) async {
        for activity in Activity<Self>.activities where activity.id == id { await activity.update(content) }
    }

    /**
     Removes cards of this kind from the lock screen at once.
     - Parameter ids: Identifiers of the cards.
     */
    static func end(_ ids: [String]) async {
        for activity in Activity<Self>.activities where ids.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    /// Removes every card of this kind, including those of an earlier launch.
    static func endAll() async {
        await end(Activity<Self>.activities.map(\.id))
    }
}
