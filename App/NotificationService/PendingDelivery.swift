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
