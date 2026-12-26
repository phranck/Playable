import XCTest

@testable import PlayableMac

/// What the notification extension learns about the language of the Mac app.
@MainActor
final class NotificationLanguageTests: XCTestCase {
    /// A new language applies at once, so an announcement from the extension must not wait for the next launch.
    func testTheExtensionLearnsANewLanguageAtOnce() throws {
        let suites = [UUID().uuidString, UUID().uuidString]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suites[0]))
        let shared = try XCTUnwrap(UserDefaults(suiteName: suites[1]))
        defer { for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) } }
        let mirror = NotificationSettingsMirror(defaults: defaults, shared: shared)
        for language in ["de", "en"] {
            defaults.set([language], forKey: "AppleLanguages")
            NotificationCenter.default.post(name: Notification.Name("LWAppLanguageDidChangeNotification"), object: nil)
            XCTAssertEqual(NotificationSettings(defaults: shared).language, language)
        }
        withExtendedLifetime(mirror) {}
    }
}
