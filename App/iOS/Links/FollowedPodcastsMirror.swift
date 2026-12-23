import Foundation

/// Copies names and covers of the followed podcasts to where the notification extension can read them.
@objc(LWFollowedPodcastsMirror)
@MainActor final class FollowedPodcastsMirror: NSObject {
    /// Source of the podcasts.
    private let catalog: LWChannelManager
    /// Source of the selection.
    private let favorites: LWPodcastFavorites
    /// Defaults of the App Group.
    private let shared: UserDefaults

    /**
     Copies the podcasts after every change of the selection or the catalog.
     - Parameters:
       - catalog: Loaded podcasts.
       - favorites: The listener's selection.
       - shared: Store the extension reads.
     */
    @objc init(catalog: LWChannelManager, favorites: LWPodcastFavorites, shared: UserDefaults) {
        self.catalog = catalog
        self.favorites = favorites
        self.shared = shared
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(copyPodcasts), name: .LWPodcastFavoritesDidChange, object: favorites)
        for name in [NSNotification.Name.LWCatalogDidFinishLoading, .LWCatalogDidRegroup] {
            center.addObserver(self, selector: #selector(copyPodcasts), name: name, object: catalog)
        }
    }

    /**
     Creates the copy in the App Group.
     - Parameters:
       - catalog: Loaded podcasts.
       - favorites: The listener's selection.
     - Returns: `nil` when the app is signed without an App Group. The extension then asks only the server.
     */
    @objc static func mirror(catalog: LWChannelManager, favorites: LWPodcastFavorites) -> FollowedPodcastsMirror? {
        NotificationSettings.shared.map { FollowedPodcastsMirror(catalog: catalog, favorites: favorites, shared: $0) }
    }

    /// Replaces the copy. A followed podcast that is not loaded keeps its earlier entry.
    @objc private func copyPodcasts() {
        let previous = FollowedPodcast.all(in: shared)
        var podcasts: [String: FollowedPodcast] = [:]
        for identifier in favorites.channelIDs {
            guard let podcast = catalog.podcast(withId: identifier), let name = podcast.name else {
                podcasts[identifier] = previous[identifier]
                continue
            }
            let entry = FollowedPodcast(name: name, cover: podcast.coverartThumbnail200URL)
            for member in podcast.members { podcasts[member.channelId] = entry }
        }
        if podcasts != previous { FollowedPodcast.store(podcasts, in: shared) }
    }
}
