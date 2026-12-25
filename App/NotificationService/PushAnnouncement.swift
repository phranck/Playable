import CloudKit
import Foundation
import UserNotifications

/**
 A reported broadcast and the notification it leads to.

 Anybody with an iCloud account can create a report. It therefore only says which podcast to look at, and every text
 and image comes from the server or from the app.
 */
struct PushAnnouncement {
    /// Phases that are announced, each with the server's states that confirm it. A preshow can turn into the show
    /// before the push arrives. The keys of the texts end with the same names.
    private static let confirmations: [String: Set<String>] = ["live": ["live"], "preshow": ["preshow", "live"]]

    /// Phase the podcast is said to have reached.
    let state: String
    /// Registration to look up.
    let channelId: String
    /// What the app knows about the podcast.
    private let podcast: FollowedPodcast?

    /**
     Reads a push from iCloud, or one in the backend's form.
     - Parameters:
       - userInfo: Complete payload.
       - podcasts: Followed podcasts by registration.
     - Returns: `nil` for anything but the start of a broadcast.
     */
    init?(userInfo: [AnyHashable: Any], podcasts: [String: FollowedPodcast]) {
        let payload = userInfo["payload"] as? [String: Any]
        let fields = (CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification)?.recordFields
        let alert = (userInfo["aps"] as? [String: Any])?["alert"] as? [String: Any]
        let titleKey = alert?["title-loc-key"] as? String
        guard let state = payload?["newState"] as? String ?? titleKey?.split(separator: "_").last.map(String.init),
              Self.confirmations[state] != nil,
              let reported = (payload ?? fields)?["channelId"] as? String
        else { return nil }
        self.state = state
        /// iCloud delivers only reports for a followed podcast, but such a report can name any registration.
        let followed = fields?["podcastId"] as? String
        channelId = podcasts.isEmpty || podcasts[reported] != nil ? reported : followed ?? reported
        podcast = podcasts[channelId]
    }

    /**
     Compares the report with the server.
     - Parameter answer: What the server says.
     - Returns: `true` also without an answer, so that a poor connection hides no broadcast.
     */
    func isConfirmed(by answer: BroadcastCheck.Answer) -> Bool {
        switch answer {
        case let .found(current, _, _): Self.confirmations[state]?.contains(current) == true
        case .missing: false
        case .unavailable: true
        }
    }

    /**
     Writes the final notification.
     - Parameters:
       - answer: What the server says.
       - settings: Choices from the app.
       - repeated: Whether the same start was announced a short time ago. It then makes no sound.
       - content: Content to change.
       - bundle: Bundle with the translations.
     - Returns: Encrypted address of the cover to add, if there is one.
     */
    func apply(_ answer: BroadcastCheck.Answer, settings: NotificationSettings, repeated: Bool = false,
               to content: UNMutableNotificationContent, bundle: Bundle = .main) -> URL? {
        var name = podcast?.name
        var cover = podcast?.cover
        let confirmed = isConfirmed(by: answer)
        if case let .found(_, serverName, serverCover) = answer {
            name = name ?? serverName
            cover = serverCover ?? cover
        }
        /// The app reads these fields when the notification is opened.
        content.userInfo["payload"] = ["channelId": channelId, "newState": confirmed ? state : "offline"]
        content.sound = confirmed && !repeated && settings.playsSound ? .default : nil
        content.interruptionLevel = confirmed && !repeated ? .active : .passive
        let text = { Self.text($0, language: settings.language, bundle: bundle) }
        content.title = confirmed ? text("channel_state_title_" + state) : ""
        if let name {
            content.body = String(format: text("channel_state_message_" + (confirmed ? state : "offline")), name)
        } else {
            content.body = text("channel_state_message_" + (confirmed ? state : "offline") + "_favorite")
        }
        return confirmed && cover?.scheme?.lowercased() == "https" ? cover : nil
    }

    /**
     Looks up a text.
     - Parameters:
       - key: Key of the text.
       - language: Language chosen in the app. The system's applies without one or without a translation.
       - bundle: Bundle with the translations.
     - Returns: The text.
     */
    private static func text(_ key: String, language: String?, bundle: Bundle) -> String {
        let chosen = language.flatMap { bundle.path(forResource: $0, ofType: "lproj") }.flatMap(Bundle.init(path:))
        return (chosen ?? bundle).localizedString(forKey: key, value: nil, table: nil)
    }
}
