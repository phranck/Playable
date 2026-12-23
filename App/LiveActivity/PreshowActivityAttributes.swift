import ActivityKit

/// Identifies the card of a favorite in its preshow. Another podcast always gets a card of its own.
struct PreshowActivityAttributes: ActivityAttributes {
    typealias ContentState = PreshowCardState

    /// Registration under which the catalog showed the podcast when the card started.
    var podcast: String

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
     Ends cards of this kind.
     - Parameters:
       - ids: Identifiers of the cards.
       - content: Last content, or `nil` to keep the current one.
       - policy: When the card leaves the lock screen.
     */
    static func end(_ ids: [String], with content: ActivityContent<ContentState>? = nil,
                    policy: ActivityUIDismissalPolicy = .immediate) async {
        for activity in Activity<Self>.activities where ids.contains(activity.id) {
            await activity.end(content, dismissalPolicy: policy)
        }
    }

    /// Removes every card of this kind, including those of an earlier launch.
    static func endAll() async {
        await end(Activity<Self>.activities.map(\.id))
    }
}
