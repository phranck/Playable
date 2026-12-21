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
    case discovery(browsing: Bool, count: Int, failure: Failure?, code: Int32?)
    /// Operator intent precedes any attempt to open or change a connection.
    case requested(action: Action, remember: Bool)
    /// Completion alone does not establish membership. The next sender reading reports it.
    case completed(action: Action, failure: Failure?)
    /// A sender callback reports changes separately from the result of an operator request.
    case change(kind: Change, volume: Float?)
    /// Each confirmed member contributes one reading, including missing levels and read errors.
    case sender(confirmedCount: Int, members: [Reading], mean: Float?, failures: [Failure])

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

    /// Only the operation is retained, even for requests that target one member.
    enum Action: String, Encodable {
        /// Membership operations include an explicit shutdown.
        case join, leave, close
        /// Changes to one level and to the mean are different tests.
        case lowerMember, lowerMean
    }

    /// Sender callbacks describe confirmed transitions without their associated strings.
    enum Change: String, Encodable {
        /// The lifetime of the direct group is independent of discovery.
        case groupCreated, groupDissolved, groupEnded
        /// A lost connection differs from an intentional departure.
        case memberJoined, memberLeft, memberLost, volumeChanged
    }

    /// Stable error codes exclude arbitrary descriptions, user info and transport details.
    enum Failure: String, Encodable {
        /// Discovery can report a refusal, a missing responder or another error.
        case refused, noResponder, discoveryFailed
        /// Public sender errors retain their category.
        case unreachable, pairingRefused, sessionEnded, invalidRequest, senderFailed
        /// Unclassified errors never fall back to their text.
        case storageFailed, other
    }

    /// A missing level without an error means that the sender has no value yet.
    struct Reading: Encodable {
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
