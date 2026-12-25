import Foundation

/// Copies the chosen language and the mode for followed podcasts to where the notification extension can read them.
@objc(LWNotificationSettingsMirror)
@MainActor final class NotificationSettingsMirror: NSObject {
    /// Store of the app's settings.
    private let defaults: UserDefaults
    /// Source of the mode.
    private let audio: LWAudioSettingsPreferences
    /// Defaults of the App Group.
    private let shared: UserDefaults

    /**
     Copies the settings now and after every change.
     - Parameters:
       - defaults: Store of the app's settings.
       - shared: Store the extension reads.
     */
    init(defaults: UserDefaults, shared: UserDefaults) {
        self.defaults = defaults
        audio = LWAudioSettingsPreferences(defaults: defaults, preview: nil)
        self.shared = shared
        super.init()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(copySettings), name: .LWAudioAnnouncementModeDidChange, object: defaults)
#if os(iOS)
        center.addObserver(self, selector: #selector(copySettings), name: .LWSettingsLanguageDidChange, object: defaults)
#else
        center.addObserver(self, selector: #selector(copySettings), name: .LWAppLanguageDidChange, object: nil)
#endif
        copySettings()
    }

    /**
     Creates the copy in the App Group.
     - Parameter defaults: Store of the app's settings.
     - Returns: `nil` when the app is signed without an App Group. The extension then uses its defaults.
     */
    @objc static func mirror(defaults: UserDefaults) -> NotificationSettingsMirror? {
        NotificationSettings.shared.map { NotificationSettingsMirror(defaults: defaults, shared: $0) }
    }

    /// Language chosen in the app, or the best match for the device.
    private var language: String? {
#if os(iOS)
        LWSettingsPreferences(defaults: defaults).effectiveLanguages.first
#else
        Bundle.preferredLocalizations(from: Bundle.main.localizations,
                                      forPreferences: defaults.stringArray(forKey: "AppleLanguages") ?? []).first
#endif
    }

    /// Replaces the copy with the current settings.
    @objc private func copySettings() {
        NotificationSettings(language: language,
                             playsSound: audio.mode(for: .followed) == .withSound).store(in: shared)
    }
}
