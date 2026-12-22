import Foundation

/// The file accepts only fixed codes and measurements. It excludes UI strings and receiver identities.
enum ProbeEvent: Encodable {
    /// One system reading. A missing `multipleRoutes` means detection is off.
    case system(
        trigger: Trigger,
        routeReason: UInt?,
        portTypes: [Port],
        volume: Float?,
        multipleRoutes: Bool?,
        browsing: Bool,
        discoveredCount: Int,
        remember: Bool
    )
    /// The current browse result includes the responder's numeric error when one is available.
    case discovery(browsing: Bool, count: Int, receivers: [Int], failure: Failure?, code: Int32?)
    /// Intent and target precede the package call. Restoration is disabled for this run.
    case requested(operation: Operation, remember: Bool)
    /// A returned write only describes execution. It provides no independent readback.
    case completed(operation: Operation, result: Result, failure: Failure?, volumeConfirmed: Bool)
    /// A sender callback reports changes separately from the result of an operator request.
    case change(group: Int, kind: Change, receivers: [Int], volume: Float?, volumeConfirmed: Bool)
    /// Each confirmed member contributes one reading, including missing levels and read errors.
    case sender(group: Int?, confirmedCount: Int, members: [Reading], mean: Float?, volumeConfirmed: Bool, failures: [Failure])

    /// System observations distinguish lifecycle, picker presentation and actual route changes.
    enum Trigger: String, Encodable {
        /// A scene transition also captures the initial route before any action.
        case active, inactive, background, unknownPhase
        /// The operator asks for a reading or changes detection.
        case manual, detectionStarted, detectionStopped
        /// System callbacks can arrive independently of picker presentation.
        case routeChanged, detectorChanged, volumeChanged, pickerOpening, pickerClosed
    }

    /// Only known output types are exported. Future port strings collapse to `other`.
    enum Port: String, Encodable {
        /// The two built-in paths distinguish the earpiece from the loudspeaker.
        case builtInReceiver, builtInSpeaker
        /// Wireless paths are classified by transport.
        case airPlay, bluetoothA2DP, bluetoothLE, bluetoothHFP
        /// Accessory paths carry no hardware names.
        case lineOut, headphones, hdmi, usbAudio, carAudio, virtual, pci, fireWire, displayPort, avb, thunderbolt, other
    }

    /// The same operation appears before and after each serialized request.
    struct Operation: Encodable {
        /// A local counter separates group lifetimes without retaining a group UUID.
        let group: Int
        /// The operator's intended action.
        let action: Action
        /// Process-local numbers of the affected receivers.
        let receivers: [Int]
        /// The requested member level or mean, absent for membership changes.
        let target: Float?
        /// Values retained for manual recovery, keyed by anonymous receiver number.
        let originals: [Int: Float]
    }

    /// A rejected preflight makes no write. A failed group call may have written some members.
    enum Result: String, Encodable {
        /// The package returned normally, threw, or the probe rejected stale inputs.
        case returned, failed, rejected
    }

    /// The action describes the target scope without identifying any hardware.
    enum Action: String, Encodable {
        /// Membership operations include an explicit shutdown.
        case join, leave, close
        /// Changes to one level and to the mean are different tests.
        case lowerMember, lowerMean, restoreMember
    }

    /// Sender callbacks describe confirmed transitions without their associated strings.
    enum Change: String, Encodable {
        /// The lifetime of the direct group is independent of discovery.
        case groupCreated, groupDissolved, groupEnded
        /// A lost connection differs from an intentional departure.
        case memberJoined, memberLeft, memberLost, volumeChanged
    }

    /// Stable error codes exclude arbitrary descriptions, user info and transport details.
    enum Failure: String, Encodable, Error {
        /// Discovery can report a refusal, a missing responder or another error.
        case refused, noResponder, discoveryFailed
        /// Public sender errors retain their category.
        case unreachable, pairingRefused, sessionEnded, invalidRequest, senderFailed
        /// Unclassified errors never fall back to their text.
        case staleReading, other
    }

    /// A missing level without an error means that the sender has no value yet.
    struct Reading: Encodable {
        /// The same process-local number follows a receiver across manual reconnects.
        let receiver: Int
        /// Only finite readings in the unit interval have a value.
        let level: Float?
        /// A failed read has a code even when the sender supplies only text.
        let failure: Failure?
    }
}

// MARK: Level validation

extension ProbeEvent {
    /// Keeps invalid floating point values from preventing the next file update.
    /// - Parameter value: A system or sender level, absent when unknown.
    /// - Returns: The level in the unit interval or `nil` for an unusable reading.
    static func level(_ value: Float?) -> Float? {
        value.flatMap { (0...1).contains($0) ? $0 : nil }
    }
}

/// A bounded JSON array for the current launch. Each replacement is ready for a foreground copy.
struct EventLog {
    /// A sequence number preserves event order when timestamps coincide.
    private struct Entry: Encodable {
        /// The first event has sequence number one. Eviction never renumbers entries.
        let sequence: Int
        /// Seconds since the Unix epoch allow comparison with the launch time.
        let timestamp: TimeInterval
        /// Only the closed event schema can enter the file.
        let event: ProbeEvent
    }

    /// Keep a short history even during frequent volume changes.
    private static let capacity = 128
    /// The temporary diagnostic file is separate from the optional volume store.
    private static let destination = URL.cachesDirectory.appending(path: "RouteProbe.json")
    /// Each launch begins with an empty history.
    private var entries: [Entry] = []
}

// MARK: Local export

extension EventLog {
    /// Replaces the file atomically so a concurrent copy sees a complete array.
    /// - Parameters:
    ///   - event: One sanitized observation in delivery order.
    ///   - destination: The app cache by default. Local checks supply an isolated file.
    /// - Throws: An encoding or write error. The next write retries the retained history.
    mutating func record(_ event: ProbeEvent, at destination: URL = Self.destination) throws {
        /// Derive the next sequence from the latest retained event.
        let sequence = (entries.last?.sequence ?? 0) + 1
        if entries.count == Self.capacity { entries.removeFirst() }
        entries.append(Entry(sequence: sequence, timestamp: Date.now.timeIntervalSince1970, event: event))
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(entries).write(to: destination, options: .atomic)
    }
}
