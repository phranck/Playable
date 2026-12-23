import Foundation

/// Everything the preshow card and its Dynamic Island show. The app translates the texts, because the
/// extension does not know the language chosen in the app.
struct PreshowCardState: Codable, Hashable, Sendable {
    /// ActivityKit rejects more than 4 KB. Two texts of this length leave room for all other fields.
    static let maximumTextBytes = 400

    /// Name of the podcast.
    var title: String
    /// Creator, shown while the start of the step is unknown.
    var detail: String?
    /// Translated names of the three steps in their order.
    var steps: [String]
    /// Position of the current step in `steps`, `nil` while it is unknown or once the broadcast is over.
    var step: Int?
    /// Fill of the current step as 0xRRGGBB.
    var stepColor: UInt32
    /// Start of the current step, `nil` unless the app saw it happen.
    var since: Date?
    /// Translated sentence with `%@` in place of the time since `since`.
    var sinceFormat: String
    /// Language and region of the texts.
    var locale: String
    /// Dated last known step. It replaces every current claim once the content is out of date.
    var lastKnown: String
    /// Result of a tap. It takes precedence over all other second lines.
    var notice: String?
    /// File name inside `SharedCovers.directory`, `nil` without a cover or App Group.
    var cover: String?
    /// Translated name of the button.
    var listenTitle: String
    /// False while a tap is being handled and once the broadcast is over.
    var canListen = true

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
    private static func shortened(_ text: String) -> String {
        var result = text
        while result.utf8.count > maximumTextBytes { result.removeLast() }
        return result
    }
}

/// Files in the App Group that the app shares with the extension.
enum SharedCovers {
    /// Folder for the cover of the preshow card, `nil` as long as the running build has no App Group.
    static var directory: URL? { folder("Preshow") }

    /**
     Locates a folder without creating it.
     - Parameter name: Name directly inside the App Group.
     - Returns: Address of the folder, or `nil` as long as the running build has no App Group.
     */
    static func folder(_ name: String) -> URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "LWAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?
            .appending(path: name, directoryHint: .isDirectory)
    }
}
