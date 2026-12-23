import UserNotifications

/// Shows on the app icon how many podcasts are on air. The loaded catalog decides, and without one the server.
@objc(LWBroadcastBadge)
@MainActor final class BroadcastBadge: NSObject {
    /// Source of the number while the app is connected.
    private let catalog: LWChannelManager
    /// Defaults of the App Group, `nil` when the app is signed without it.
    private let shared: UserDefaults?
    /// Asks the server for the number, `nil` in its answer without one.
    private let load: (@escaping @MainActor (NSNumber?) -> Void) -> Void
    /// Changes the icon.
    private let show: (Int) -> Void
    /// Copy that was written last.
    private var known: KnownPodcasts?
    /// Callers the next request answers.
    private var waiting: [(Bool) -> Void] = []
    /// A request is on its way.
    private var loading = false
    /// Counts the numbers from the catalog, so that an older answer of the server cannot replace one.
    private var updates = 0

    /**
     Follows the catalog. Nothing changes before it was loaded.
     - Parameters:
       - catalog: Loaded podcasts.
       - shared: Store the notification extension reads.
       - load: Asks the server.
       - show: Changes the icon.
     */
    @objc init(catalog: LWChannelManager, shared: UserDefaults?, load: @escaping (@escaping @MainActor (NSNumber?) -> Void) -> Void,
               show: @escaping (Int) -> Void) {
        self.catalog = catalog
        self.shared = shared
        self.load = load
        self.show = show
        known = KnownPodcasts.stored(in: shared)
        super.init()
        for name in [NSNotification.Name.LWCatalogDidFinishLoading, .LWCatalogDidRegroup, .LWPushNotificationChannelStateUpdated] {
            NotificationCenter.default.addObserver(self, selector: #selector(catalogChanged), name: name, object: catalog)
        }
    }

    /**
     Creates the number of the real icon.
     - Parameter catalog: Loaded podcasts.
     - Returns: A badge that asks the configured server.
     */
    @objc static func badge(catalog: LWChannelManager) -> BroadcastBadge {
        let shared = NotificationSettings.shared
        return BroadcastBadge(catalog: catalog, shared: shared) { completion in
            Task {
                let count = PodliveServer.current.map { BroadcastCount(server: $0, defaults: shared) }
                completion(await count?.value().map(NSNumber.init(value:)))
            }
        } show: { number in
            /// Fails without the permission, and then there is no number to keep current.
            UNUserNotificationCenter.current().setBadgeCount(number, withCompletionHandler: nil)
        }
    }

    /// Takes the number of the list "Live now". A failed load leaves the last one in place.
    @objc private func catalogChanged() {
        guard catalog.lastError == nil, let live = catalog.liveChannels else { return }
        updates += 1
        rememberPodcasts()
        publish(live.count)
    }

    /// Copies what groups the registrations. States and counts change all the time and are not part of it.
    private func rememberPodcasts() {
        guard let shared else { return }
        let registrations = catalog.loadedChannels.map {
            KnownPodcasts.Registration(id: $0.channelId, name: $0.name, website: $0.websiteURL?.absoluteString, feed: $0.feedURL?.absoluteString)
        }
        let corrections = catalog.corrections.flatMap { value in
            JSONSerialization.isValidJSONObject(value) ? try? JSONSerialization.data(withJSONObject: value, options: .sortedKeys) : nil
        }
        let current = KnownPodcasts(registrations: registrations.sorted { $0.id < $1.id }, corrections: corrections)
        guard current != known else { return }
        known = current
        current.store(in: shared)
    }

    /**
     Shows a number.
     - Parameter number: Podcasts on air. Zero removes the number from the icon.
     */
    private func publish(_ number: Int) {
        if BroadcastCount.record(number, in: shared) { show(number) }
    }

    /// Repeats the last number, because iOS ignores one that came before the permission.
    @objc func showAgain() {
        if let number = BroadcastCount.recorded(in: shared) { publish(number) }
    }

    /**
     Asks the server for the number. Calls during a request share the next one, because it can miss their change.
     - Parameter completion: Receives once whether the number is current.
     */
    @objc func refresh(completion: @escaping (Bool) -> Void) {
        waiting.append(completion)
        if !loading { startRequest() }
    }

    /// Answers everybody who is waiting now, then those who came meanwhile.
    private func startRequest() {
        let callers = waiting
        let previous = updates
        waiting = []
        loading = true
        load { [self] number in
            loading = false
            let overtaken = updates != previous
            if let number, !overtaken { publish(number.intValue) }
            for caller in callers { caller(number != nil || overtaken) }
            if !waiting.isEmpty, !loading { startRequest() }
        }
    }
}
