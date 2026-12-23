import Foundation

/// The choices the notification extension needs. The app writes this copy, and its own settings stay the source.
struct NotificationSettings: Equatable, Sendable {
    /// Key of the language in the App Group.
    private static let languageKey = "NotificationLanguage"
    /// Key of the sound choice in the App Group.
    private static let soundKey = "NotificationPlaysSound"

    /// Language chosen in the app, `nil` for the system's.
    var language: String?
    /// Whether an announcement of a followed podcast makes a sound.
    var playsSound = true

    /// Defaults of the App Group, `nil` when the app is signed without it.
    static var shared: UserDefaults? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "LWAppGroup") as? String,
              FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
        else { return nil }
        return UserDefaults(suiteName: group)
    }

    /**
     Holds the given choices.
     - Parameters:
       - language: Language code, `nil` for the system's language.
       - playsSound: Whether announcements make a sound.
     */
    init(language: String? = nil, playsSound: Bool = true) {
        self.language = language
        self.playsSound = playsSound
    }

    /**
     Reads the copy. Missing values mean the system's language and a sound.
     - Parameter defaults: Defaults of the App Group, if there are any.
     */
    init(defaults: UserDefaults?) {
        self.init(language: defaults?.string(forKey: Self.languageKey),
                  playsSound: defaults?.object(forKey: Self.soundKey) as? Bool ?? true)
    }

    /**
     Replaces the copy.
     - Parameter defaults: Defaults of the App Group.
     */
    func store(in defaults: UserDefaults) {
        defaults.set(language, forKey: Self.languageKey)
        defaults.set(playsSound, forKey: Self.soundKey)
    }
}
