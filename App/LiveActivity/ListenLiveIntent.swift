import AppIntents

/// A tap on Listen Live. Both protocols make the system run it in the app's process, which it launches in the
/// background if necessary, even while the iPhone is locked.
struct ListenLiveIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Playable"
    /// The action only makes sense on a visible card, not in Shortcuts.
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    /// Creates the player and with it `receiver`. Set at every launch, because no window exists after a tap on the lock screen.
    @MainActor static var prepare: (() -> Void)?
    /// Set by the app as soon as it owns a player. It returns once the card shows the result.
    @MainActor static var receiver: ((String) async -> Void)?

    /// The podcast shown when the button was drawn.
    @Parameter(title: "Podcast") var podcast: String

    init() {}

    /**
     Describes the tap for one card.
     - Parameter podcast: Identifier from the attributes of the card.
     */
    init(podcast: String) {
        self.podcast = podcast
    }

    /// An app without a backend can never play, so its card disappears.
    @MainActor func perform() async throws -> some IntentResult {
        if Self.receiver == nil { Self.prepare?() }
        if let receiver = Self.receiver {
            await receiver(podcast)
        } else {
            await PreshowActivityAttributes.endAll()
        }
        return .result()
    }
}
