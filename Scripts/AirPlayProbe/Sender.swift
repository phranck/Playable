import Foundation
import PlayableAirplay

/// Serializes blocking package operations outside the main actor. Only the probe owns this group.
actor Sender {
    /// One requested operation. A connection can take control of a real receiver.
    enum Request: Sendable {
        /// Start a group or add a receiver. The first connection determines whether to restore levels.
        case join(AirPlayReceiver, remember: Bool)
        /// Disconnect one member by its discovery identifier.
        case leave(String)
        /// Reduce a known member level, or the mean when the identifier is absent.
        case quieter(String?)
        /// Release every connection, including those for receivers missing from discovery.
        case close
    }

    /// The last known state of a member, independent of whether Bonjour still reports it.
    struct Member: Identifiable, Sendable {
        /// The stable receiver identifier supplied by the group.
        let id: String
        /// A package level from zero to one, or `nil` if the package has no reading.
        let level: Float?
        /// A failed read is distinct from a successful read with no known level.
        var readError: (any Error)?
    }

    /// The package state after a request or asynchronous event.
    struct Snapshot: Sendable {
        /// Only confirmed members appear. The initial group is empty.
        var members: [Member] = []
        /// The mean is unavailable until every member reports a level.
        var mean: Float?
        /// An error from the optional volume store, absent until a write fails.
        var storageError: String?
        /// Capture a connection failure before releasing the group's transport.
        var endedBecause: String?
    }

    /// No session exists until the operator chooses a receiver.
    private var group: AirPlayGroup?
    /// A separate file in the probe sandbox is opened only for an explicit restoration test.
    private var memory: AirPlayVolumeMemory?
    /// Limit each write test to a downward step of five percentage points on the package scale.
    private static let decrement: Float = 0.05
    /// A dedicated name distinguishes the probe from a normal playback session on the receiver.
    private static let source = "Route Probe"
    /// Store only probe levels across reconnects and launches in this app's sandbox.
    private static let store = URL.documentsDirectory.appending(path: "probe-levels.json")
}

// MARK: Sender operations

extension Sender {
    /// Applies a manual test and forwards package events without retaining the interface.
    /// - Parameters:
    ///   - request: One operation on the current group.
    ///   - event: Receives asynchronous membership and volume events on the main queue.
    /// - Throws: A storage or transport error, including an unavailable level.
    func perform(_ request: Request, event: @escaping @Sendable (AirPlayEvent) -> Void) throws {
        switch request {
        case .join(let receiver, let remember):
            if let group {
                try group.add(receiver)
            } else {
                memory = remember ? try AirPlayVolumeMemory(fileURL: Self.store, enabled: true) : nil
                group = try AirPlayGroup(receivers: [receiver], senderName: Self.source, volumeMemory: memory)
                group?.observeChanges(event)
            }
        case .leave(let identifier):
            guard let group else { throw AirPlayError.sessionEnded }
            if group.memberIDs == [identifier] {
                close()
            } else {
                try group.remove(identifier)
            }
        case .quieter(let identifier):
            guard let group else { throw AirPlayError.sessionEnded }
            if let identifier {
                guard let level = try group.volume(of: identifier) else { throw AirPlayError.invalidRequest }
                try group.setVolume(max(0, level - Self.decrement), for: identifier)
            } else {
                guard let mean = group.averageVolume else { throw AirPlayError.invalidRequest }
                try group.setAverageVolume(max(0, mean - Self.decrement))
            }
        case .close:
            close()
        }
    }

    /// Releases an ended group so that a later test can bind the timing ports again.
    /// - Returns: Membership and the package's cached levels, including unavailable readings.
    func snapshot() -> Snapshot {
        guard let group else { return Snapshot() }
        guard group.isRunning else {
            /// Preserve the last diagnostics even if the group ended before observation began.
            let final = Snapshot(storageError: memory?.lastStorageError, endedBecause: group.endedBecause)
            close()
            return final
        }
        /// A member can leave between reading the membership list and reading its volume.
        let members = group.memberIDs.map { identifier in
            do {
                return Member(id: identifier, level: try group.volume(of: identifier))
            } catch {
                return Member(id: identifier, level: nil, readError: error)
            }
        }
        return Snapshot(
            members: members,
            mean: members.allSatisfy { $0.level != nil } ? group.averageVolume : nil,
            storageError: memory?.lastStorageError
        )
    }
}

// MARK: Cleanup

private extension Sender {
    /// Stops the sender and drops the open store without deleting saved levels.
    func close() {
        group?.dissolve()
        group = nil
        memory = nil
    }
}
