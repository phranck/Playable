import AVFoundation
import PlayableAirplay
import SwiftUI

/// Keeps system route observations separate from the direct sender's membership.
@MainActor @Observable final class Probe {
    /// The last system snapshot is empty until the first observation.
    private(set) var system = ""
    /// Discovery starts empty. A missing advertisement does not disconnect a group member.
    private(set) var receivers: [AirPlayReceiver] = []
    /// Confirmed sender state starts disconnected.
    private(set) var snapshot = Sender.Snapshot()
    /// A pending request prevents a second selection until the package responds.
    private(set) var busy = false
    /// The local log starts empty and survives switches between test modes.
    private(set) var log = ""
    /// Only structured observations are copied to the sandbox.
    @ObservationIgnored private var export = EventLog()
    /// Restoration requires explicit opt-in before opening a group.
    var remember = false
    /// System detection is off until explicitly selected.
    private(set) var detecting = false
    /// The browser exists only during a manual direct discovery test.
    private var browser: AirPlayDiscovery?
    /// Distinguish callbacks already queued when the operator stops a browse.
    private var generation = 0
    /// One sender owns all timing ports for the direct test.
    private let sender = Sender()
    /// The system detector starts disabled and stops in the background.
    private let detector = AVRouteDetector()
    /// Bound the in-memory log during repeated volume events.
    private static let historyLimit = 12_000
    /// A failed start still has a browser object so its error remains visible until stopped.
    var browsing: Bool { browser != nil }
}

// MARK: Observations

extension Probe {
    /// Enables the system detector or releases it when the screen leaves the foreground.
    /// - Parameter enabled: `true` only for an explicit system test.
    func detect(_ enabled: Bool) {
        detecting = enabled
        detector.isRouteDetectionEnabled = enabled
        recordSystem(enabled ? .detectionStarted : .detectionStopped)
    }

    /// Records all reported ports without assuming a one-to-one mapping to receivers.
    /// - Parameters:
    ///   - trigger: The event that triggered the reading.
    ///   - routeReason: Numeric route change code, absent for other readings.
    func recordSystem(_ trigger: ProbeEvent.Trigger, routeReason: UInt? = nil) {
        /// Read the shared session without activating playback.
        let session = AVAudioSession.sharedInstance()
        /// Both displays use the same observation, including the case of zero outputs.
        let outputs = session.currentRoute.outputs
        /// The observed output level is independent of the direct sender.
        let volume = session.outputVolume
        /// Hardware descriptions stay on screen.
        let ports = outputs.map { port in "\(port.portType.rawValue): \(port.portName) [\(port.uid)]" }
        /// Disabled detection gives no evidence about the presence of remote routes.
        let multiple = detecting ? detector.multipleRoutesDetected : nil
        system = "Multiple routes: \(multiple.map(String.init) ?? "off")\nSystem volume: \(volume)\nOutputs: \(ports)"
        /// The export receives no port descriptions or notification dictionaries.
        let event = ProbeEvent.system(
            trigger: trigger,
            routeReason: routeReason,
            portTypes: outputs.map { ProbeEvent.Port($0.portType) },
            volume: ProbeEvent.level(volume),
            multipleRoutes: multiple,
            browsing: browser?.isBrowsing ?? false,
            discoveredCount: receivers.count,
            remember: remember
        )
        note("\(trigger.rawValue) \(routeReason.map(String.init) ?? "")\n\(system)", event)
    }

    /// Starts or stops both Bonjour service queries. Check for early and late refusals.
    func toggleBrowse() {
        generation += 1
        if let browser {
            browser.stop()
            self.browser = nil
            receivers = []
            note("Discovery stopped", .discovery(browsing: false, count: 0, failure: nil, code: nil))
            return
        }
        browser = AirPlayDiscovery(deliveringOn: .main) { [weak self, generation] found in
            guard
                let self,
                self.generation == generation
            else {
                return
            }
            self.receivers = found
            self.recordDiscovery()
        }
        recordDiscovery()
    }

    /// Logs the request before pairing and reads actual membership again after success or failure.
    /// - Parameter request: The only pending action allowed against the direct sender.
    func send(_ request: Sender.Request) {
        guard !busy else { return }
        busy = true
        /// Capture the action without its target before the asynchronous operation.
        let action = ProbeEvent.Action(request)
        note("Requested \(request)", .requested(action: action, remember: remember))
        Task { [self] in
            do {
                try await sender.perform(request) { [weak self] event in
                    Task { @MainActor in
                        if let change = ProbeEvent(change: event) {
                            self?.note("Event \(event)", change)
                        }
                        await self?.refresh()
                    }
                }
                note("Request completed", .completed(action: action, failure: nil))
            } catch {
                note("Request failed: \(error)", .completed(action: action, failure: .init(error)))
            }
            await refresh()
            busy = false
        }
    }

    /// Reads the current package state after events or a return from the background.
    func refresh() async {
        snapshot = await sender.snapshot()
        note("Sender: \(snapshot)", .init(snapshot: snapshot))
    }
}

// MARK: Diagnostics

private extension Probe {
    /// Records both the package error and the receiver set because an empty list is ambiguous.
    func recordDiscovery() {
        guard let browser else { return }
        /// An empty successful search is distinguishable from a refusal at start or later.
        let problem: (ProbeEvent.Failure?, Int32?) = switch browser.problem {
        case .refused(let code): (.refused, code)
        case .noResponder(let code): (.noResponder, code)
        case .failed(let code): (.discoveryFailed, code)
        case nil: (nil, nil)
        }
        /// Keep the responder's numeric result separate from the receiver list.
        let event = ProbeEvent.discovery(browsing: browser.isBrowsing, count: receivers.count, failure: problem.0, code: problem.1)
        note("Browsing: \(browser.isBrowsing), problem: \(String(describing: browser.problem)), IDs: \(receivers.map(\.id))", event)
    }

    /// Keeps the newest screen entries first and records the corresponding sanitized event.
    /// - Parameters:
    ///   - text: Local screen details that must never enter the export.
    ///   - event: The only input to the file writer.
    func note(_ text: String, _ event: ProbeEvent) {
        /// Report a write failure on screen without logging the path or error description.
        var message = text
        do {
            try export.record(event)
        } catch {
            message += "\nEvent log write failed: \((error as NSError).code)"
        }
        log = String("\(Date.now.formatted(date: .omitted, time: .standard)) \(message)\n\(log)".prefix(Self.historyLimit))
    }
}

// MARK: Export conversions

private extension ProbeEvent.Port {
    /// Maps the SDK's open string type to known output types.
    /// - Parameter port: One reported output type, never a hardware description.
    init(_ port: AVAudioSession.Port) {
        switch port {
        case .builtInReceiver: self = .builtInReceiver
        case .builtInSpeaker: self = .builtInSpeaker
        case .airPlay: self = .airPlay
        case .bluetoothA2DP: self = .bluetoothA2DP
        case .bluetoothLE: self = .bluetoothLE
        case .bluetoothHFP: self = .bluetoothHFP
        case .lineOut: self = .lineOut
        case .headphones: self = .headphones
        case .HDMI: self = .hdmi
        case .usbAudio: self = .usbAudio
        case .carAudio: self = .carAudio
        case .virtual: self = .virtual
        case .PCI: self = .pci
        case .fireWire: self = .fireWire
        case .displayPort: self = .displayPort
        case .AVB: self = .avb
        case .thunderbolt: self = .thunderbolt
        default: self = .other
        }
    }
}

private extension ProbeEvent.Action {
    /// Discards receiver data and retains only the scope of the operator's action.
    /// - Parameter request: The pending direct sender operation.
    init(_ request: Sender.Request) {
        switch request {
        case .join: self = .join
        case .leave: self = .leave
        case .quieter(nil): self = .lowerMean
        case .quieter: self = .lowerMember
        case .close: self = .close
        }
    }
}

private extension ProbeEvent.Failure {
    /// Classifies errors without querying their descriptions or metadata.
    /// - Parameter error: A package failure or an unclassified error.
    init(_ error: any Error) {
        switch error as? AirPlayError {
        case .unreachable: self = .unreachable
        case .pairingRefused: self = .pairingRefused
        case .sessionEnded: self = .sessionEnded
        case .invalidRequest: self = .invalidRequest
        case .senderFailed: self = .senderFailed
        case nil: self = .other
        }
    }
}

private extension ProbeEvent {
    /// Keeps the transition and optional level. Discovery uses a separate count.
    /// - Parameter change: A package callback that can contain identifiers and failure reasons.
    init?(change: AirPlayEvent) {
        switch change {
        case .groupCreated: self = .change(kind: .groupCreated, volume: nil)
        case .groupDissolved: self = .change(kind: .groupDissolved, volume: nil)
        case .groupEnded: self = .change(kind: .groupEnded, volume: nil)
        case .memberJoined: self = .change(kind: .memberJoined, volume: nil)
        case .memberLeft: self = .change(kind: .memberLeft, volume: nil)
        case .memberLost: self = .change(kind: .memberLost, volume: nil)
        case .volumeChanged(_, let level): self = .change(kind: .volumeChanged, volume: Self.level(level))
        default: return nil
        }
    }

    /// Counts only members reported by the sender, even when discovery ends.
    /// - Parameter snapshot: The confirmed group state after a request, callback or foreground transition.
    init(snapshot: Sender.Snapshot) {
        /// A position in this array identifies no particular device across snapshots.
        let readings = snapshot.members.map { Reading(level: Self.level($0.level), failure: $0.readError.map(Failure.init)) }
        /// The package supplies free text for these two failures. Export only their categories.
        var failures: [Failure] = []
        if snapshot.storageError != nil { failures.append(.storageFailed) }
        if snapshot.endedBecause != nil { failures.append(.sessionEnded) }
        self = .sender(confirmedCount: readings.count, members: readings, mean: Self.level(snapshot.mean), failures: failures)
    }
}
