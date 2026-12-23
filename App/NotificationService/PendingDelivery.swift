import Foundation
import UserNotifications

/// Hands a finished text to the system exactly once, with the cover or without it. The lock protects both values,
/// because the download and the end of the time limit arrive on different threads.
final class PendingDelivery: @unchecked Sendable {
    /// Orders the download and the time limit.
    private let lock = NSLock()
    /// Content with its final texts.
    private let content: UNMutableNotificationContent
    /// The system's handler, `nil` after the delivery.
    private var handler: ((UNNotificationContent) -> Void)?

    /**
     Holds content back until its cover arrives.
     - Parameters:
       - content: Content with its final texts.
       - handler: Receives the content once.
     */
    init(content: UNMutableNotificationContent, handler: @escaping (UNNotificationContent) -> Void) {
        self.content = content
        self.handler = handler
    }

    /**
     Changes the content unless it was already delivered.
     - Parameter change: Receives the content and returns the address of its cover.
     - Returns: The address, or `nil` after the delivery.
     */
    func update(_ change: (UNMutableNotificationContent) -> URL?) -> URL? {
        lock.withLock { handler == nil ? nil : change(content) }
    }

    /**
     Adds the number for the app icon unless the content was already delivered.
     - Parameters:
       - badge: Podcasts on air.
       - defaults: Defaults of the App Group, where the app looks up the last number.
     */
    func setBadge(_ badge: Int, defaults: UserDefaults?) {
        lock.withLock {
            guard handler != nil else { return }
            _ = BroadcastCount.record(badge, in: defaults)
            content.badge = badge as NSNumber
        }
    }

    /**
     Delivers the content. Later calls have no effect.
     - Parameter cover: Image file, or `nil` to deliver the text alone. An unreadable image is left out.
     */
    func deliver(cover: URL? = nil) {
        lock.lock()
        defer { lock.unlock() }
        guard let handler else { return }
        self.handler = nil
        if let cover, let attachment = try? UNNotificationAttachment(identifier: "cover", url: cover) {
            content.attachments = [attachment]
        }
        handler(content)
    }
}
