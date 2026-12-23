import Foundation

/// What the notification extension knows about a followed podcast without asking the server.
struct FollowedPodcast: Equatable, Sendable {
    /// Key of the copy in the App Group.
    private static let storeKey = "FollowedPodcasts"

    /// Name as the app shows it.
    let name: String
    /// Address of the cover, if there is one.
    let cover: URL?

    /**
     Reads the copy the app has written.
     - Parameter defaults: Defaults of the App Group, if there are any.
     - Returns: One entry for every registration of every followed podcast. Empty before the first copy.
     */
    static func all(in defaults: UserDefaults?) -> [String: FollowedPodcast] {
        let stored = defaults?.dictionary(forKey: storeKey) as? [String: [String: String]] ?? [:]
        return stored.compactMapValues { fields in
            fields["name"].map { FollowedPodcast(name: $0, cover: fields["cover"].flatMap(URL.init(string:))) }
        }
    }

    /**
     Replaces the copy.
     - Parameters:
       - podcasts: Followed podcasts by registration.
       - defaults: Defaults of the App Group.
     */
    static func store(_ podcasts: [String: FollowedPodcast], in defaults: UserDefaults) {
        defaults.set(podcasts.mapValues { podcast in
            var fields = ["name": podcast.name]
            fields["cover"] = podcast.cover?.absoluteString
            return fields
        }, forKey: storeKey)
    }
}
