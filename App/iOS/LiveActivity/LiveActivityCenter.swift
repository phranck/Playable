import ActivityKit
import UIKit

/// The only owner of the system's card. It turns snapshots of the app into ActivityKit calls and keeps their order.
@objc(LWLiveActivityCenter)
@MainActor final class LiveActivityCenter: NSObject, LWLiveActivityDisplay {
    /// The system ends every Live Activity after eight hours.
    private static let lifetime: TimeInterval = 8 * 60 * 60
    /// The system waits only a few seconds for a terminating app.
    private static let terminationTimeout: TimeInterval = 2

    var commandHandler: LWLiveActivityHandler?

    /// Folder for covers, `nil` without an App Group.
    @objc static var coverDirectory: URL? { SharedCovers.directory }

    /// The card started by this launch.
    private var card: Activity<PlaybackActivityAttributes>?
    /// End of the card's lifetime.
    private var expiry = Date.distantPast
    /// Podcast of the latest content.
    private var podcast: String?
    /// Latest call to the system. The next one waits for it.
    private var pending: Task<Void, Never>?

    /// Removes cards of an earlier launch and takes over the buttons.
    override init() {
        super.init()
        let leftovers = Activity<PlaybackActivityAttributes>.activities.map(\.id)
        enqueue { await PlaybackActivityAttributes.end(leftovers) }
        PlaybackCommandIntent.receiver = { [weak self] button, podcast in
            self?.commandHandler?(Self.command(for: button), podcast)
            await self?.pending?.value
        }
        NotificationCenter.default.addObserver(self, selector: #selector(terminate),
                                               name: UIApplication.willTerminateNotification, object: nil)
    }

    func show(_ content: LWLiveActivityContent) -> Bool {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            hide()
            return false
        }
        let samePodcast = podcast == content.podcast
        podcast = content.podcast
        let state = PlaybackCardState(content)
        if let card {
            switch card.activityState {
            case .dismissed where samePodcast && Date.now < expiry:
                /// The listener swiped the card away. It returns with the next podcast or after Stop.
                return true
            case .ended, .dismissed:
                hide()
            default:
                let update = ActivityContent(state: state, staleDate: expiry)
                enqueue { [id = card.id] in await PlaybackActivityAttributes.update(id, to: update) }
                return true
            }
        }
        expiry = Date.now + Self.lifetime
        /// The request fails while the app is in the background. The caller offers the content again.
        card = try? Activity.request(attributes: PlaybackActivityAttributes(), content: ActivityContent(state: state, staleDate: expiry))
        return card != nil
    }

    func hide() {
        guard let card else { return }
        self.card = nil
        enqueue { [id = card.id] in await PlaybackActivityAttributes.end([id]) }
    }

    /**
     Translates a button of the card into the command of the remote controls.
     - Parameter button: Tapped button.
     - Returns: The matching command bit.
     */
    static func command(for button: PlaybackButton) -> LWRemoteCommands {
        switch button {
        case .play: .play
        case .pause: .pause
        case .stop: .stop
        }
    }

    /// Runs one call after all earlier ones.
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = pending
        pending = Task {
            await previous?.value
            await operation()
        }
    }

    /// A closed app cannot play, so its card must not keep counting. The process ends when this returns.
    @objc private func terminate() {
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            await PlaybackActivityAttributes.endAll()
            finished.signal()
        }
        _ = finished.wait(timeout: .now() + Self.terminationTimeout)
    }
}

extension PlaybackCardState {
    /**
     Copies a snapshot into the form that travels to the extension.
     - Parameter content: Snapshot with translated texts.
     */
    init(_ content: LWLiveActivityContent) {
        let primary: PlaybackButton? = switch content.primaryCommand {
        case .pause: .pause
        case .play: .play
        default: nil
        }
        self.init(podcast: content.podcast, title: content.title, detail: content.detail, badge: content.badge,
                  badgeColor: content.badgeColor?.rgb ?? 0, listeners: content.listeners, listenersLabel: content.listenersLabel,
                  colors: content.colors?.map(\.rgb) ?? [], cover: content.cover, startedAt: content.startedAt,
                  stoppedClock: content.stoppedClock, primary: primary, primaryTitle: content.primaryTitle, stopTitle: content.stopTitle)
        limitTexts()
    }
}

private extension UIColor {
    /// The color as 0xRRGGBB without its opacity.
    var rgb: UInt32 {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: nil)
        return [red, green, blue].reduce(0) { $0 << 8 | UInt32((min(max($1, 0), 1) * 255).rounded()) }
    }
}
