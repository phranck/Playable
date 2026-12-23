import AppIntents

/// A tap on the card. Both protocols make the system run it in the app's process, even while the iPhone is locked.
struct PlaybackCommandIntent: AudioPlaybackIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Playable"
    /// The action only makes sense on a visible card, not in Shortcuts.
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    /// Set by the app as soon as it owns a player. It returns once the card shows the result.
    @MainActor static var receiver: ((PlaybackButton, String) async -> Void)?

    /// Raw value of a `PlaybackButton`.
    @Parameter(title: "Button") var button: String
    /// The podcast shown when the button was drawn.
    @Parameter(title: "Podcast") var podcast: String

    init() {}

    /**
     Describes the tap for one drawn button.
     - Parameters:
       - button: Requested action.
       - podcast: Identifier from the state the button belongs to.
     */
    init(button: PlaybackButton, podcast: String) {
        self.button = button.rawValue
        self.podcast = podcast
    }

    /// A card without a player is left over from a terminated app, so it disappears.
    @MainActor func perform() async throws -> some IntentResult {
        guard let receiver = Self.receiver else {
            await PlaybackActivityAttributes.endAll()
            return .result()
        }
        if let button = PlaybackButton(rawValue: button) { await receiver(button, podcast) }
        return .result()
    }
}
