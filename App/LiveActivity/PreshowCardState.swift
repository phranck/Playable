import Foundation

/// Everything the preshow card and its Dynamic Island show. The app translates the texts, because the
/// extension does not know the language chosen in the app.
struct PreshowCardState: Codable, Hashable, Sendable {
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
    /// File name inside the folder of `SharedCovers.preshow`, `nil` without a cover or App Group.
    var cover: String?
    /// Translated name of the button.
    var listenTitle: String
    /// False while a tap is being handled and once the broadcast is over.
    var canListen = true

    /// Shortens the texts from the catalog, whose length nobody limits.
    mutating func limitTexts() {
        title = PlaybackCardState.shortened(title)
        detail = detail.map(PlaybackCardState.shortened)
    }
}
