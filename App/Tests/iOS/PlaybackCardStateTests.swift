import UIKit
import XCTest

/// Checks the content that travels to the extension. No test starts a real Live Activity.
@MainActor final class PlaybackCardStateTests: XCTestCase {
    /// ActivityKit rejects a larger state.
    private static let systemLimit = 4096

    /// Builds a complete snapshot of a playing podcast.
    private func content(title: String = "Metaebene", detail: String = "Metaebene") -> LWLiveActivityContent {
        let content = LWLiveActivityContent()
        content.podcast = UUID().uuidString
        content.title = title
        content.detail = detail
        content.badge = "LIVE"
        content.badgeColor = UIColor(red: 1, green: 0.2, blue: 0, alpha: 1)
        content.listeners = "214"
        content.listenersLabel = "214 listeners"
        content.colors = [.red, .green, .blue, .white]
        content.cover = UUID().uuidString + ".jpg"
        content.startedAt = .now
        content.primaryCommand = .pause
        content.primaryTitle = "Pause"
        content.stopTitle = "Stop"
        return content
    }

    /// Colors and commands keep their meaning on the way to the extension.
    func testSnapshotKeepsItsValues() {
        let state = PlaybackCardState(content())
        XCTAssertEqual(state.badgeColor, 0xff3300)
        XCTAssertEqual(state.colors, [0xff0000, 0x00ff00, 0x0000ff, 0xffffff])
        XCTAssertEqual(state.primary, .pause)
        XCTAssertEqual(state.title, "Metaebene")
        let waiting = content()
        waiting.primaryCommand = []
        XCTAssertNil(PlaybackCardState(waiting).primary)
    }

    /// Texts of any length stay below the limit and keep whole characters.
    func testLongTextsStayBelowTheSystemLimit() throws {
        let long = String(repeating: "👩‍👩‍👧‍👦\"", count: 500)
        let state = PlaybackCardState(content(title: long, detail: long))
        XCTAssertTrue(long.hasPrefix(state.title))
        XCTAssertFalse(state.title.isEmpty)
        XCTAssertLessThan(try JSONEncoder().encode(state).count, Self.systemLimit)
    }

    /// Every button of the card stands for exactly one remote command.
    func testButtonsMapToRemoteCommands() {
        XCTAssertEqual(LiveActivityCenter.command(for: .play), .play)
        XCTAssertEqual(LiveActivityCenter.command(for: .pause), .pause)
        XCTAssertEqual(LiveActivityCenter.command(for: .stop), .stop)
    }

    /// A tap reaches the app with its action and podcast.
    func testIntentDeliversTheTap() async throws {
        defer { PlaybackCommandIntent.receiver = nil }
        var received: [String] = []
        PlaybackCommandIntent.receiver = { button, podcast in received = [button.rawValue, podcast] }
        _ = try await PlaybackCommandIntent(button: .stop, podcast: "podcast").perform()
        XCTAssertEqual(received, ["stop", "podcast"])
    }
}
