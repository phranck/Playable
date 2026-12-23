import CloudKit
import Foundation
import UserNotifications

/// A broadcast push from the backend and the changes the listener's settings make to it.
struct PushAnnouncement {
    /// Phases the backend announces. The keys of the texts end with the same names.
    private static let states: Set<String> = ["live", "preshow"]

    /// Phase the podcast has reached.
    let state: String
    /// Name of the podcast.
    let name: String
    /// Address of the cover, only if it is encrypted.
    let cover: URL?
    /// The fields under the names the app reads when the notification is opened.
    private let payload: [String: Any]

    /**
     Reads the backend's part of a push.
     - Parameter userInfo: Complete payload.
     - Returns: `nil` for anything but the start of a broadcast.
     */
    init?(userInfo: [AnyHashable: Any]) {
        guard let payload = userInfo["payload"] as? [String: Any] ?? Self.cloudPayload(userInfo),
              let state = payload["newState"] as? String, Self.states.contains(state),
              let name = payload["channelName"] as? String, !name.isEmpty
        else { return nil }
        self.state = state
        self.name = name
        self.payload = payload
        let address = (payload["imageUrl"] as? String).flatMap(URL.init(string:))
        cover = address?.scheme?.lowercased() == "https" ? address : nil
    }

    /**
     Applies the chosen language and sound. iOS has already filled in the texts in the system's language, which
     stay where no language was chosen.
     - Parameters:
       - settings: Choices from the app.
       - content: Content to change.
       - bundle: Bundle with the translations.
     */
    func apply(_ settings: NotificationSettings, to content: UNMutableNotificationContent, bundle: Bundle = .main) {
        content.userInfo["payload"] = payload
        /// The tone named by the backend is not part of the app.
        content.sound = settings.playsSound ? .default : nil
        guard let language = settings.language,
              let title = Self.text("channel_state_title_" + state, language: language, bundle: bundle),
              let format = Self.text("channel_state_message_" + state, language: language, bundle: bundle)
        else { return }
        content.title = title
        content.body = String(format: format, name)
    }

    /**
     Reads a push that iCloud sends for a reported broadcast.
     - Parameter userInfo: Complete payload.
     - Returns: The backend's fields, or `nil` for any other push.
     */
    private static func cloudPayload(_ userInfo: [AnyHashable: Any]) -> [String: Any]? {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) as? CKQueryNotification,
              let alert = (userInfo["aps"] as? [String: Any])?["alert"] as? [String: Any],
              let state = (alert["title-loc-key"] as? String)?.split(separator: "_").last,
              let name = (alert["loc-args"] as? [Any])?.first as? String,
              let channel = notification.recordFields?["channelId"] as? String
        else { return nil }
        /// A long address arrives in two parts.
        let cover = ["coverStart", "coverEnd"].compactMap { notification.recordFields?[$0] as? String }.joined()
        return ["channelId": channel, "newState": String(state), "channelName": name, "imageUrl": cover]
    }

    /**
     Looks up a text in one language, regardless of the system's.
     - Parameters:
       - key: Key shared with the app and the backend.
       - language: Language code.
       - bundle: Bundle with the translations.
     - Returns: `nil` if the language or the text is missing.
     */
    private static func text(_ key: String, language: String, bundle: Bundle) -> String? {
        guard let path = bundle.path(forResource: language, ofType: "lproj"), let table = Bundle(path: path) else { return nil }
        let text = table.localizedString(forKey: key, value: nil, table: nil)
        return text == key ? nil : text
    }
}
