import UserNotifications

/// Adapts a broadcast push to the listener's settings and adds the cover before iOS shows it.
final class NotificationService: UNNotificationServiceExtension {
    /// Content waiting for its cover.
    private var delivery: PendingDelivery?
    /// Download to stop when the time is up.
    private var download: URLSession?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        guard let announcement = PushAnnouncement(userInfo: request.content.userInfo),
              let content = request.content.mutableCopy() as? UNMutableNotificationContent
        else {
            contentHandler(request.content)
            return
        }
        announcement.apply(NotificationSettings(defaults: NotificationSettings.shared), to: content)
        let delivery = PendingDelivery(content: content, handler: contentHandler)
        guard let cover = announcement.cover else {
            delivery.deliver()
            return
        }
        self.delivery = delivery
        download = CoverDownload.start(cover) { delivery.deliver(cover: $0) }
    }

    /// Delivers the text without the cover, just before iOS would show the unchanged push.
    override func serviceExtensionTimeWillExpire() {
        delivery?.deliver()
        download?.invalidateAndCancel()
    }
}
