import UserNotifications

/// Checks a broadcast push and adapts it to the listener's settings before the system shows it.
final class NotificationService: UNNotificationServiceExtension {
    /// Longest delay of an announcement for the number on the app icon.
    private static let badgePatience = Duration.seconds(1)
    /// Content waiting for the server's answer or its cover.
    private var delivery: PendingDelivery?
    /// Check and download to stop when the time is up.
    private var work: Task<Void, Never>?
    /// Count to stop when the time is up.
    private var count: Task<Void, Never>?

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let shared = NotificationSettings.shared
        guard let announcement = PushAnnouncement(userInfo: request.content.userInfo, podcasts: FollowedPodcast.all(in: shared)),
              let content = request.content.mutableCopy() as? UNMutableNotificationContent
        else {
            contentHandler(request.content)
            return
        }
        let settings = NotificationSettings(defaults: shared)
        /// Applies if the time runs out before the server has answered.
        _ = announcement.apply(.unavailable, settings: settings, to: content)
        let delivery = PendingDelivery(content: content, handler: contentHandler)
        self.delivery = delivery
        let server = PodliveServer.current
#if os(iOS)
        /// Runs beside the check. Without an answer the icon keeps its number. The Mac's icon has none.
        count = Task {
            let shared = NotificationSettings.shared
            guard let server, let number = await BroadcastCount(server: server, defaults: shared).value() else { return }
            delivery.setBadge(number, defaults: shared)
        }
#endif
        let count = self.count
        work = Task {
            let answer = await server.map(BroadcastCheck.init)?.answer(for: announcement.channelId) ?? .unavailable
            let repeated = announcement.isConfirmed(by: answer)
                && AnnouncementHistory(defaults: shared).record([announcement.channelId], state: announcement.state)
            let cover = delivery.update { content in
#if os(macOS)
                content.userInfo[AnnouncementHistory.checkedKey] = true
#endif
                return announcement.apply(answer, settings: settings, repeated: repeated, to: content)
            }
            guard let cover, !Task.isCancelled else {
                await count?.finish(within: Self.badgePatience)
                delivery.deliver()
                return
            }
            /// The count goes on during the download and is left out if it takes longer.
            _ = CoverDownload.start(cover) { delivery.deliver(cover: $0) }
        }
    }

    /// Delivers the text without the cover, just before the system would show the unchanged push.
    override func serviceExtensionTimeWillExpire() {
        delivery?.deliver()
        work?.cancel()
        count?.cancel()
    }
}
