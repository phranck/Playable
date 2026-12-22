import Foundation
import PlayableAirplay

/// Serializes blocking package operations outside the main actor. Only the probe owns this group.
actor Sender {
    /// One requested operation. A connection can take control of a real receiver.
    enum Request: Sendable {
        /// Start or extend a group without consulting saved levels.
        case join(AirPlayReceiver)
        /// Disconnect one member by its discovery identifier.
        case leave(String)
        /// Apply one explicitly authorized change.
        case write(VolumeWrite)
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
        /// The reason recorded before releasing the transport. Only disconnected snapshots carry it.
        var end: ProbeEvent.Change?
    }

    /// No session exists until the operator chooses a receiver.
    private var group: AirPlayGroup?
    /// The next serialized snapshot consumes the terminal reason once.
    private var end: ProbeEvent.Change?
    /// A dedicated name distinguishes the probe from a normal playback session on the receiver.
    private static let source = "Route Probe"
}

// MARK: Sender operations

extension Sender {
    /// Applies a manual test and forwards package events without retaining the interface.
    /// - Parameters:
    ///   - request: One operation on the current group.
    ///   - event: Receives asynchronous membership and volume events on the main queue.
    /// - Throws: A package failure or a rejected preflight when the authorized values no longer match.
    func perform(_ request: Request, event: @escaping @Sendable (AirPlayEvent) -> Void) throws {
        switch request {
        case .join(let receiver):
            if let group {
                try group.add(receiver)
            } else {
                end = nil
                // A prior run may have saved levels. A reconnect must open a new member without replaying them.
                group = try AirPlayGroup(receivers: [receiver], senderName: Self.source, volumeMemory: nil)
                group?.observeChanges(event)
            }
        case .leave(let identifier):
            guard let group else { throw AirPlayError.sessionEnded }
            if group.memberIDs == [identifier] {
                try disconnect()
            } else {
                try group.remove(identifier)
            }
        case .write(let write):
            guard
                let group,
                group.isRunning,
                (try? write.matches(group.memberIDs, level: group.volume(of:))) == true
            else {
                throw ProbeEvent.Failure.staleReading
            }
            if let identifier = write.receiver {
                try group.setVolume(write.target, for: identifier)
            } else {
                try group.setAverageVolume(write.target)
            }
        case .close:
            try disconnect()
        }
    }

    /// Releases an ended group so that a later test can bind the timing ports again.
    /// - Returns: Membership and the package's cached levels, including unavailable readings.
    func snapshot() -> Snapshot {
        defer { end = nil }
        guard let group else { return Snapshot(end: end) }
        /// A member can leave between reading the membership list and reading its volume.
        let members = group.memberIDs.map { identifier in
            do {
                return Member(id: identifier, level: ProbeEvent.level(try group.volume(of: identifier)))
            } catch {
                return Member(id: identifier, level: nil, readError: error)
            }
        }
        guard
            group.isRunning,
            !members.isEmpty
        else {
            release(.groupEnded)
            return Snapshot(end: end)
        }
        /// Calculate the mean from the exact readings exported together.
        let levels = members.compactMap(\.level)
        return Snapshot(members: members, mean: levels.count == members.count ? levels.reduce(0, +) / Float(levels.count) : nil)
    }
}

// MARK: Cleanup

private extension Sender {
    /// Only a live group can be closed intentionally.
    /// - Throws: A session failure if the transport has already stopped.
    func disconnect() throws {
        guard
            let group,
            group.isRunning,
            !group.memberIDs.isEmpty
        else {
            throw AirPlayError.sessionEnded
        }
        release(.groupDissolved)
    }

    /// Detach before cleanup because `dissolve()` can emit a second terminal callback.
    /// - Parameter reason: Intentional dissolution or an unexpected loss.
    func release(_ reason: ProbeEvent.Change) {
        end = reason
        group?.stopObservingChanges()
        group?.dissolve()
        group = nil
    }
}
