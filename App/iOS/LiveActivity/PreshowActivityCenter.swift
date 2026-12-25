import ActivityKit
import UIKit

/// The only owner of the system's preshow card. The card outlives the app, because its button can start the app
/// again.
@objc(LWPreshowActivityCenter)
@MainActor final class PreshowActivityCenter: NSObject, LWPreshowActivityDisplay {
    /// A tap is settled within this time, or the app no longer exists.
    private static let noticeLifetime: TimeInterval = 30
    /// Time to read why the card ended.
    private static let farewell: TimeInterval = 60

    var listenHandler: LWPreshowListenHandler?
    var dismissHandler: ((String) -> Void)?

    /// Folder for covers, `nil` without an App Group.
    @objc static var coverDirectory: URL? { SharedCovers.directory }

    /// The visible card, possibly started by an earlier launch.
    private var card: Activity<PreshowActivityAttributes>?
    /// Latest content. The card itself reports it only after the update has finished.
    private var state: PreshowCardState?
    /// End of the last confirmed content, regardless of a notice in front of it.
    private var staleDate: Date?
    /// Reports when the card is swiped away.
    private var observation: Task<Void, Never>?
    /// Keeps the calls to the system in order.
    private let queue = CardQueue()

    var podcast: String? { card?.attributes.podcast }

    /// Takes over a card of an earlier launch and its button. Playback cards of an earlier version disappear.
    override init() {
        super.init()
        let existing = Activity<PreshowActivityAttributes>.activities
        if let card = existing.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
            observe(card)
            state = card.content.state
            staleDate = card.content.staleDate
        }
        let others = existing.map(\.id).filter { $0 != card?.id }
        queue.add { await PreshowActivityAttributes.end(others) }
        queue.add { await PlaybackActivityAttributes.removeLeftovers() }
        ListenLiveIntent.receiver = { [weak self] podcast in await self?.listen(to: podcast) }
    }

    /**
     Allows a tap to start the player in an app that the system launched without a window.
     - Parameter handler: Creates the player and its cards on the first tap.
     */
    @objc static func prepareListening(_ handler: @escaping @MainActor () -> Void) {
        ListenLiveIntent.prepare = handler
    }

    func show(_ content: LWPreshowContent) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            hide()
            return false
        }
        if card != nil, podcast != content.podcast { hide() }
        var state = PreshowCardState(content)
        if state.cover == nil { state.cover = self.state?.cover }
        if card == nil {
            /// A tap can run the app in the background, where it must not start another card.
            guard UIApplication.shared.applicationState != .background,
                  let card = try? Activity.request(attributes: PreshowActivityAttributes(podcast: content.podcast),
                                                   content: ActivityContent(state: state, staleDate: content.staleDate))
            else { return false }
            observe(card)
        } else {
            update(state, until: content.staleDate)
        }
        self.state = state
        staleDate = content.staleDate
        return true
    }

    func showNotice(_ notice: String, waiting: Bool) {
        guard var state else { return }
        state.notice = notice
        state.canListen = !waiting
        /// The notice extends the life of the card, but not of a step that expires before it.
        let noticeEnd = Date.now + Self.noticeLifetime
        if waiting, (staleDate ?? .distantPast) < noticeEnd { state.step = nil }
        self.state = state
        update(state, until: waiting ? noticeEnd : staleDate)
    }

    func end(withNotice notice: String) {
        guard let card, var state else { return }
        state.notice = notice
        state.canListen = false
        state.step = nil
        release()
        queue.add { [id = card.id, last = ActivityContent(state: state, staleDate: nil)] in
            await PreshowActivityAttributes.end([id], with: last, policy: .after(.now + Self.farewell))
        }
    }

    func hide() {
        guard let card else { return }
        release()
        queue.add { [id = card.id] in await PreshowActivityAttributes.end([id]) }
    }

    /**
     Delivers a tap and waits for its result and the resulting calls to the system.
     - Parameter podcast: Podcast of the tapped card.
     */
    private func listen(to podcast: String) async {
        guard let listenHandler else { return }
        await withCheckedContinuation { continuation in listenHandler(podcast) { continuation.resume() } }
        await queue.finish()
    }

    /**
     Updates the visible card.
     - Parameters:
       - state: Complete new state.
       - staleDate: End of its validity.
     */
    private func update(_ state: PreshowCardState, until staleDate: Date?) {
        guard let card else { return }
        queue.add { [id = card.id, content = ActivityContent(state: state, staleDate: staleDate)] in
            await PreshowActivityAttributes.update(id, to: content)
        }
    }

    /**
     Makes a card the visible one and waits for its end.
     - Parameter card: Started or taken over.
     */
    private func observe(_ card: Activity<PreshowActivityAttributes>) {
        self.card = card
        observation = Task { [weak self, id = card.id, states = card.activityStateUpdates] in
            for await state in states where state == .dismissed || state == .ended {
                guard !Task.isCancelled else { return }
                self?.cardEnded(id)
                return
            }
        }
    }

    /// Reports a card that this object did not end itself.
    private func cardEnded(_ id: String) {
        guard let card, card.id == id else { return }
        hide()
        dismissHandler?(card.attributes.podcast)
    }

    /// Forgets the card before the system has ended it.
    private func release() {
        observation?.cancel()
        observation = nil
        card = nil
        state = nil
        staleDate = nil
    }
}

extension PreshowCardState {
    /**
     Copies a snapshot into the form that travels to the extension.
     - Parameter content: Snapshot with translated texts.
     */
    init(_ content: LWPreshowContent) {
        self.init(title: content.title, detail: content.detail, steps: content.steps, step: content.step.rawValue,
                  stepColor: content.stepColor?.rgb ?? 0, since: content.since, sinceFormat: content.sinceFormat,
                  locale: content.locale, lastKnown: content.lastKnown, notice: nil, cover: content.cover,
                  listenTitle: content.listenTitle)
        limitTexts()
    }
}

extension UIColor {
    /// The color as 0xRRGGBB without its opacity.
    var rgb: UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        return [red, green, blue].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }
}
