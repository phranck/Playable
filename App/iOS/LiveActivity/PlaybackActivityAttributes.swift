import ActivityKit
import Foundation

/// Reaches playback cards that an earlier version of the app left on the lock screen. ActivityKit lists cards only
/// through their attributes type, so this type keeps the name it had when they started.
struct PlaybackActivityAttributes: ActivityAttributes {
    /// Has no fields, so it can read the content of every earlier version.
    struct ContentState: Codable, Hashable {}

    /// Folder in the App Group in which the playback card kept its cover.
    private static let coverFolder = "LiveActivity"

    /// Removes every playback card and its cover. Does nothing once they are gone.
    static func removeLeftovers() async {
        for activity in Activity<Self>.activities { await activity.end(nil, dismissalPolicy: .immediate) }
        if let folder = SharedCovers.folder(coverFolder) { try? FileManager.default.removeItem(at: folder) }
    }
}
