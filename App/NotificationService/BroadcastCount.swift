import Foundation

/// Asks the Podlive server how many podcasts are on air, for the number on the app icon while the app is closed.
struct BroadcastCount: Sendable {
    /// States the catalog treats as on air.
    private static let states = ["preshow", "live", "postshow", "break", "test"]
    /// Key of the last number in the App Group.
    private static let shownKey = "ShownBroadcasts"
    /// Leaves enough of the 30 seconds iOS allows.
    private static let timeLimit: TimeInterval = 8

    /// Server with the registrations.
    private let server: PodliveServer
    /// What the app knows about the podcasts, `nil` before its first catalog.
    private let podcasts: KnownPodcasts?

    /**
     Prepares a count.
     - Parameters:
       - server: Server to ask.
       - defaults: Defaults of the App Group, if there are any.
     */
    init(server: PodliveServer, defaults: UserDefaults?) {
        self.server = server
        podcasts = KnownPodcasts.stored(in: defaults)
    }

    /**
     Loads only the registrations on air and combines those of one podcast.
     - Parameter configuration: Session without stored cookies or cache. Tests supply their own.
     - Returns: Number of podcasts, or `nil` without a usable answer or before the app has loaded its first catalog.
     */
    func value(configuration: URLSessionConfiguration = .ephemeral) async -> Int? {
        let condition: [String: Any] = ["isEnabled": true, "state": ["$in": Self.states]]
        guard let podcasts, let json = try? JSONSerialization.data(withJSONObject: condition) else { return nil }
        let query = [URLQueryItem(name: "where", value: String(decoding: json, as: UTF8.self)),
                     URLQueryItem(name: "keys", value: "name,websiteUrl,rssFeedUrl"), URLQueryItem(name: "limit", value: "1000")]
        guard let answer = await server.load("classes/Channel", query: query, timeLimit: Self.timeLimit, configuration: configuration),
              answer.status == 200,
              let content = try? JSONSerialization.jsonObject(with: answer.body) as? [String: Any],
              let results = content["results"] as? [[String: Any]]
        else { return nil }
        return podcasts.count(onAir: results.compactMap { fields in
            guard let id = fields["objectId"] as? String else { return nil }
            return KnownPodcasts.Registration(id: id, name: fields["name"] as? String, website: Self.address(fields["websiteUrl"]),
                                              feed: Self.address(fields["rssFeedUrl"]))
        })
    }

    /**
     Reads an address the way the catalog does.
     - Parameter value: Field of the server.
     - Returns: The address, or `nil` for anything but a usable text.
     */
    private static func address(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return (NSURL(string: text) as URL?)?.absoluteString
    }

    /**
     Reads the number the icon got last.
     - Parameter defaults: Defaults of the App Group, if there are any.
     - Returns: `nil` before the first number.
     */
    static func recorded(in defaults: UserDefaults?) -> Int? {
        defaults?.object(forKey: shownKey) as? Int
    }

    /**
     Remembers the number the icon gets.
     - Parameters:
       - number: Number of podcasts on air.
       - defaults: Defaults of the App Group, if there are any.
     - Returns: Whether the icon needs it. A repeated zero can only clear the notification center.
     */
    static func record(_ number: Int, in defaults: UserDefaults?) -> Bool {
        let previous = recorded(in: defaults)
        if previous != number { defaults?.set(number, forKey: shownKey) }
        return number != 0 || previous != 0
    }
}
