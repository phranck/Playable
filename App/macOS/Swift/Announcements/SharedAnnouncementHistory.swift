import Foundation

/// The announcements this Mac has already made, shared by the running app and its notification extension.
@objc(LWSharedAnnouncementHistory)
final class SharedAnnouncementHistory: NSObject {
    /// Set by the notification extension in every push it has compared with the history.
    @objc static let checkedKey = AnnouncementHistory.checkedKey

    /// Starts in the App Group.
    private let history: AnnouncementHistory

    /**
     Opens the history.
     - Parameter defaults: Defaults of the App Group. Without them nothing counts as announced.
     */
    @objc init(defaults: UserDefaults?) {
        history = AnnouncementHistory(defaults: defaults)
        super.init()
    }

    /// Opens the history of this app's own App Group.
    override convenience init() {
        self.init(defaults: NotificationSettings.shared)
    }

    /**
     Adds a start under every registration of its podcast.
     - Parameters:
       - registrations: Registrations of the podcast.
       - state: Name of the state it reached.
     - Returns: Whether the app or the extension announced it a short time ago.
     */
    @objc func record(_ registrations: [String], state: String) -> Bool {
        history.record(registrations, state: state)
    }
}
