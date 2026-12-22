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
    /// Process-local receiver numbers, group lifetime and manual recovery levels.
    var run = ProbeRun()
    /// A callback during a snapshot requires one more read before accepting another request.
    private var refreshPending = false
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
            remember: false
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
            note("Discovery stopped", .discovery(browsing: false, count: 0, receivers: [], failure: nil, code: nil))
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

    /// Consumes the single write permission before sending a member or group target.
    /// - Parameters:
    ///   - receiver: One receiver, or `nil` to reduce the mean.
    ///   - restoring: Reset that receiver to its first pretest value. Defaults to a reduction.
    func write(_ receiver: String?, restoring: Bool = false) {
        guard
            !busy,
            let write = run.prepare(receiver, levels: snapshot.members.map { ($0.id, $0.level) }, restoring: restoring)
        else {
            return
        }
        send(.write(write))
    }

    /// Logs the request before pairing and reads actual membership again after success or failure.
    /// - Parameter request: The only pending action allowed against the direct sender.
    func send(_ request: Sender.Request) {
        guard
            !busy,
            let operation = operation(for: request)
        else {
            return
        }
        busy = true
        run.allowWrite = false
        note("Requested \(operation)", .requested(operation: operation, remember: false))
        Task { [self] in
            do {
                try await sender.perform(request) { [weak self, generation = operation.group] event in
                    Task { @MainActor in
                        await self?.receive(event, generation: generation)
                    }
                }
                completed(request, operation, .returned, nil)
            } catch {
                /// A preflight rejection makes no setter call.
                let failure = error as? ProbeEvent.Failure ?? .init(error)
                completed(request, operation, failure == .staleReading ? .rejected : .failed, failure)
            }
            await readSender()
        }
    }

    /// Reads the current package state after events or a return from the background.
    func refresh() async {
        if busy {
            refreshPending = true
            return
        }
        busy = true
        await readSender()
    }
}

// MARK: Diagnostics

private extension Probe {
    /// Keep requests locked out until any terminal snapshot has retired its observer's generation.
    func readSender() async {
        repeat {
            refreshPending = false
            record(await sender.snapshot())
        } while refreshPending
        busy = false
    }

    /// Records membership and cached readings before another request can open a group.
    /// - Parameter next: The latest serialized result from the sender.
    func record(_ next: Sender.Snapshot) {
        /// Preserve the source lifetime for the terminal snapshot.
        let generation = run.group
        if let generation, next.members.isEmpty {
            if let end = run.finish(generation, end: next.end, members: snapshot.members.map(\.id)) {
                note("Event \(end)", end)
            }
        }
        snapshot = next
        /// Report only the cached values for this exact membership.
        let readings = next.members.map { member in
            ProbeEvent.Reading(receiver: run.number(member.id), level: member.level, failure: member.readError.map(ProbeEvent.Failure.init))
        }
        /// A transport loss can arrive without a reason string.
        let event = ProbeEvent.sender(
            group: generation,
            confirmedCount: readings.count,
            members: readings,
            mean: next.mean,
            volumeConfirmed: false,
            failures: next.end == .groupEnded ? [.sessionEnded] : []
        )
        note("Sender: \(event)", event)
    }

    /// Captures the same anonymous scope for the request and its eventual outcome.
    /// - Parameter request: The pending action with its in-memory package identifiers.
    /// - Returns: The exportable intent, absent if there is no group for this operation.
    func operation(for request: Sender.Request) -> ProbeEvent.Operation? {
        /// Preserve the last confirmed scope for group writes and shutdown.
        let members = snapshot.members.map(\.id)
        switch request {
        case .join(let receiver):
            _ = run.join()
            return run.operation(.join, [receiver.id])
        case .leave(let identifier):
            return run.operation(.leave, [identifier])
        case .write(let write):
            /// A reset always targets one member, including after a reconnect.
            let action: ProbeEvent.Action = write.restoring ? .restoreMember : (write.receiver == nil ? .lowerMean : .lowerMember)
            return run.operation(action, write.receiver.map { [$0] } ?? members, write: write)
        case .close:
            return run.operation(.close, members)
        }
    }

    /// Logs the API outcome without inferring that the receiver applied a level.
    /// - Parameters:
    ///   - request: In-memory originals for a setter that may have partially succeeded.
    ///   - operation: The anonymous scope captured before the request.
    ///   - result: Whether the call returned, threw or failed preflight.
    ///   - failure: Sanitized category for unsuccessful calls.
    func completed(
        _ request: Sender.Request,
        _ operation: ProbeEvent.Operation,
        _ result: ProbeEvent.Result,
        _ failure: ProbeEvent.Failure?
    ) {
        if case .write(let write) = request { run.retainOriginals(write, result: result) }
        /// A later manual reconnect supplies a separate observation.
        let event = ProbeEvent.completed(operation: operation, result: result, failure: failure, volumeConfirmed: false)
        note("Execution: \(event)", event)
    }

    /// Rejects retired observers before logging or asking the sender for state.
    /// - Parameters:
    ///   - event: An event delivered by this group's observer.
    ///   - generation: The observer's original lifetime, even for volume callbacks without a group ID.
    func receive(_ event: AirPlayEvent, generation: Int) async {
        guard run.group == generation else { return }
        /// Terminal callbacks only request a snapshot. The actor records the reason before cleanup.
        let change: ProbeEvent? = switch event {
        case .groupCreated(_, let members): run.change(generation, .groupCreated, members)
        case .memberJoined(_, let member): run.change(generation, .memberJoined, [member])
        case .memberLeft(_, let member): run.change(generation, .memberLeft, [member])
        case .memberLost(_, let member, _): run.change(generation, .memberLost, [member])
        case .volumeChanged(let member, let level): run.change(generation, .volumeChanged, [member], volume: level)
        case .groupEnded, .groupDissolved: nil
        default: nil
        }
        if let change { note("Event \(change)", change) }
        await refresh()
    }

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
        let event = ProbeEvent.discovery(
            browsing: browser.isBrowsing,
            count: receivers.count,
            receivers: receivers.map { run.number($0.id) },
            failure: problem.0,
            code: problem.1
        )
        note("Discovery: \(event)", event)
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
