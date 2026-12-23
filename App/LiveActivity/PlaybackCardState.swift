import Foundation

/// Everything the card and the Dynamic Island show. The app translates the texts, because the extension
/// does not know the language chosen in the app.
struct PlaybackCardState: Codable, Hashable, Sendable {
    /// ActivityKit rejects more than 4 KB. Four texts of this length leave room for all other fields.
    static let maximumTextBytes = 400

    /// Identifies the connected registration, so a late tap never controls the next podcast.
    var podcast: String
    /// Name of the podcast.
    var title: String
    /// Creator, or a notice while connecting and after a lost connection.
    var detail: String?
    /// Broadcast state in capitals.
    var badge: String?
    /// Fill of the broadcast state as 0xRRGGBB.
    var badgeColor: UInt32
    /// Formatted number of listeners.
    var listeners: String
    /// The same number with its unit for VoiceOver.
    var listenersLabel: String
    /// Main colors of the cover as 0xRRGGBB with the most common first. Empty without a cover.
    var colors: [UInt32]
    /// File name inside the folder of `SharedCovers.playback`, `nil` without a cover or App Group.
    var cover: String?
    /// Origin of the running clock. The device counts on its own from here.
    var startedAt: Date?
    /// Clock reading of a paused or interrupted broadcast.
    var stoppedClock: String?
    /// Pause or Play, `nil` while only Stop is possible.
    var primary: PlaybackButton?
    /// Translated name of `primary`.
    var primaryTitle: String?
    /// Translated name of the Stop button.
    var stopTitle: String

    /// Shortens the texts from the catalog, whose length nobody limits.
    mutating func limitTexts() {
        title = Self.shortened(title)
        detail = detail.map(Self.shortened)
    }

    /**
     Keeps whole characters, because half an emoji would be invalid text.
     - Parameter text: Any text from the catalog.
     - Returns: The longest beginning within `maximumTextBytes`.
     */
    static func shortened(_ text: String) -> String {
        var result = text
        while result.utf8.count > maximumTextBytes { result.removeLast() }
        return result
    }
}

/// Actions offered on the card.
enum PlaybackButton: String, Codable, Sendable {
    case play, pause, stop
}

/// Folder in the App Group that holds the cover of one kind of card. Each kind empties only its own.
enum SharedCovers: String {
    case playback = "LiveActivity"
    case preshow = "Preshow"

    /// `nil` as long as the running build has no App Group.
    var directory: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "LWAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: rawValue, directoryHint: .isDirectory)
    }
}
