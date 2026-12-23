import Foundation

/// What decides which registrations are one podcast, kept from the app's catalog for the time the app is closed.
struct KnownPodcasts: Codable, Equatable, Sendable {
    /// The fields of a registration that identify its podcast.
    struct Registration: Codable, Equatable, Sendable {
        /// Identifier on the server.
        let id: String
        /// Name as registered.
        let name: String?
        /// Address of the website, in the form the catalog compares.
        let website: String?
        /// Address of the feed, in the form the catalog compares.
        let feed: String?
    }

    /// Key of the copy in the App Group.
    private static let storeKey = "KnownPodcasts"

    /// Every registration of the catalog, in a fixed order.
    var registrations: [Registration]
    /// Corrections of the grouping as JSON, `nil` for the built-in ones.
    var corrections: Data?

    /**
     Reads the copy the app has written.
     - Parameter defaults: Defaults of the App Group, if there are any.
     - Returns: `nil` before the first copy.
     */
    static func stored(in defaults: UserDefaults?) -> KnownPodcasts? {
        defaults?.data(forKey: storeKey).flatMap { try? JSONDecoder().decode(KnownPodcasts.self, from: $0) }
    }

    /**
     Replaces the copy.
     - Parameter defaults: Defaults of the App Group.
     */
    func store(in defaults: UserDefaults) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.storeKey) }
    }

    /**
     Counts podcasts with the rule of the catalog. An offline registration can connect two others, so all of them matter.
     - Parameter onAir: Registrations on air. Their fields replace the known ones, and new registrations join.
     - Returns: Number of podcasts with at least one of these registrations.
     */
    func count(onAir: [Registration]) -> Int {
        var known = Dictionary(registrations.map { ($0.id, $0) }) { $1 }
        for registration in onAir { known[registration.id] = registration }
        let identities = known.values.map { LWPodcastIdentity(identifier: $0.id, name: $0.name, website: $0.website, feed: $0.feed) }
        let rules = corrections.flatMap { try? JSONSerialization.jsonObject(with: $0, options: .fragmentsAllowed) }
        let groups = LWPodcastGrouping.groups(forIdentities: identities, corrections: rules ?? LWPodcastGrouping.defaultCorrections)
        let identifiers = Set(onAir.map(\.id))
        return groups.count { !identifiers.isDisjoint(with: $0) }
    }
}
