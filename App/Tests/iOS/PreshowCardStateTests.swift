import UIKit
import XCTest

/// Checks what the preshow card may claim and how its button reaches the app. No test starts a real Live Activity.
@MainActor final class PreshowCardStateTests: XCTestCase {
    /// ActivityKit rejects a larger state.
    private static let systemLimit = 4096

    /// Builds a complete snapshot of a favorite in its live step.
    private func content(title: String = "Freak Show") -> LWPreshowContent {
        let content = LWPreshowContent()
        content.podcast = UUID().uuidString
        content.title = title
        content.detail = title
        content.steps = ["Preshow", "Live", "Postshow"]
        content.step = .live
        content.stepColor = UIColor(red: 1, green: 0.2, blue: 0, alpha: 1)
        content.since = .now
        content.sinceFormat = "Started %@ ago"
        content.locale = "en_US"
        content.lastKnown = "Live at 8:14 PM"
        content.cover = UUID().uuidString + ".jpg"
        content.listenTitle = "Listen Live"
        content.staleDate = .now
        return content
    }

    /// Values keep their meaning on the way to the extension.
    func testSnapshotKeepsItsValues() {
        let state = PreshowCardState(content())
        XCTAssertEqual(state.step, 1)
        XCTAssertEqual(state.stepColor, 0xff3300)
        XCTAssertNil(state.notice)
        XCTAssertTrue(state.canListen)
    }

    /// Expired content names no current step.
    func testStaleCardClaimsNoStep() {
        let state = PreshowCardState(content())
        XCTAssertEqual(state.currentStep(isStale: false), 1)
        XCTAssertNil(state.currentStep(isStale: true))
        var ended = state
        ended.step = nil
        XCTAssertNil(ended.currentStep(isStale: false))
    }

    /// An app terminated during a tap cannot leave its card connecting. A result stays readable.
    func testAbandonedTapRestoresTheButton() {
        var state = PreshowCardState(content())
        state.notice = "Connecting…"
        state.canListen = false
        XCTAssertFalse(state.offersListening(isStale: false))
        XCTAssertEqual(state.currentNotice(isStale: false), "Connecting…")
        XCTAssertTrue(state.offersListening(isStale: true))
        XCTAssertNil(state.currentNotice(isStale: true))
        state.canListen = true
        XCTAssertEqual(state.currentNotice(isStale: true), "Connecting…")
    }

    /// Texts of any length stay below the limit.
    func testLongTextsStayBelowTheSystemLimit() throws {
        let long = String(repeating: "👩‍👩‍👧‍👦\"", count: 500)
        let state = PreshowCardState(content(title: long))
        XCTAssertTrue(long.hasPrefix(state.title))
        XCTAssertLessThan(try JSONEncoder().encode(state).count, Self.systemLimit)
    }

    /// The first tap after a launch creates the player before it is delivered.
    func testIntentPreparesTheAppOnce() async throws {
        let prepare = ListenLiveIntent.prepare, receiver = ListenLiveIntent.receiver
        defer {
            ListenLiveIntent.prepare = prepare
            ListenLiveIntent.receiver = receiver
        }
        var launches = 0, podcasts: [String] = []
        ListenLiveIntent.receiver = nil
        ListenLiveIntent.prepare = {
            launches += 1
            ListenLiveIntent.receiver = { podcasts.append($0) }
        }
        _ = try await ListenLiveIntent(podcast: "first").perform()
        _ = try await ListenLiveIntent(podcast: "second").perform()
        XCTAssertEqual(launches, 1)
        XCTAssertEqual(podcasts, ["first", "second"])
    }

    /// A playback card of an earlier version can only be removed if its content is still readable.
    func testEarlierPlaybackCardStaysReadable() throws {
        let content = Data(#"{"podcast":"first","title":"Freak Show","colors":[255],"stopTitle":"Stop"}"#.utf8)
        XCTAssertNoThrow(try JSONDecoder().decode(PlaybackActivityAttributes.ContentState.self, from: content))
        XCTAssertNoThrow(try JSONDecoder().decode(PlaybackActivityAttributes.self, from: Data("{}".utf8)))
    }

    /// Calls to the system keep their order even when an earlier one takes longer.
    func testQueueKeepsTheOrder() async {
        let queue = CardQueue()
        var order: [Int] = []
        queue.add {
            try? await Task.sleep(for: .milliseconds(50))
            order.append(1)
        }
        queue.add { order.append(2) }
        await queue.finish()
        XCTAssertEqual(order, [1, 2])
    }
}
