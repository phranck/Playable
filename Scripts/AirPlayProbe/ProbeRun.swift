/// The probe owns one run for the process. Real identifiers never enter an encodable type.
struct ProbeRun {
    /// Only discovery and sender identifiers are keys. Numbers start at one and are never reused.
    private(set) var numbers: [String: Int] = [:]
    /// Each attempt to open a new group consumes one number, including a failed attempt.
    private var lastGroup = 0
    /// The current observer's lifetime ends before a later connection can receive callbacks.
    private(set) var group: Int?
    /// Recovery values survive disconnects and partial failures until this process exits.
    private(set) var originals: [String: Float] = [:]
    /// One explicit permission covers a single write or reset.
    var allowWrite = false
    /// The largest requested reduction is five percentage points on the package scale.
    private static let decrement: Float = 0.05
}

// MARK: Receiver and group lifetimes

extension ProbeRun {
    /// Reuses a number even if discovery no longer lists the receiver.
    /// - Parameter identifier: A stable package identifier kept only in memory.
    /// - Returns: The receiver's number within this process.
    mutating func number(_ identifier: String) -> Int {
        if let number = numbers[identifier] { return number }
        /// New numbers follow first sighting order.
        let number = numbers.count + 1
        numbers[identifier] = number
        return number
    }

    /// Starts a lifetime only when opening a group. Additional joins share its observer.
    /// - Returns: The number captured by the observer before it can enqueue a callback.
    mutating func join() -> Int {
        if let group { return group }
        lastGroup += 1
        group = lastGroup
        return lastGroup
    }

    /// Resolves targets once so that completion can refer to the same receivers even after a failure.
    /// - Parameters:
    ///   - action: The requested membership or level operation.
    ///   - identifiers: All receivers in its scope.
    ///   - write: Member or mean target and preflight values, absent for membership operations.
    /// - Returns: The anonymous operation, or `nil` outside a group lifetime.
    mutating func operation(_ action: ProbeEvent.Action, _ identifiers: [String], write: VolumeWrite? = nil) -> ProbeEvent.Operation? {
        guard let group else { return nil }
        /// Retain the requested originals for manual recovery after partial group writes.
        var saved: [Int: Float] = [:]
        /// The real identifiers stay in this process.
        let receivers = identifiers.map { identifier in
            /// One number follows this receiver regardless of discovery order.
            let alias = number(identifier)
            if let write { saved[alias] = originals[identifier] ?? write.before[identifier] }
            return alias
        }
        return .init(group: group, action: action, receivers: receivers, target: write?.target, originals: saved)
    }

    /// Converts only callbacks from the current observer. Cleanup callbacks have no authority over the outcome.
    /// - Parameters:
    ///   - generation: The number captured when the observer was installed.
    ///   - kind: A package transition. The sender snapshot owns terminal outcomes.
    ///   - identifiers: Receivers named by the callback.
    ///   - volume: An optional package value that can echo a requested level.
    /// - Returns: An anonymous change, or `nil` for a retired or terminal callback.
    mutating func change(_ generation: Int, _ kind: ProbeEvent.Change, _ identifiers: [String], volume: Float? = nil) -> ProbeEvent? {
        guard
            generation == group,
            kind != .groupDissolved,
            kind != .groupEnded
        else {
            return nil
        }
        allowWrite = false
        /// Convert only after checking the lifetime, including for callbacks with no package group ID.
        let receivers = identifiers.map { number($0) }
        return .change(group: generation, kind: kind, receivers: receivers, volume: ProbeEvent.level(volume), volumeConfirmed: false)
    }

    /// Retires a group once. Failed openings have no terminal event.
    /// - Parameters:
    ///   - generation: Lifetime that produced the empty snapshot.
    ///   - end: The reason captured before cleanup, absent for an unsuccessful opening.
    ///   - members: Last observed membership before shutdown.
    /// - Returns: A single terminal event, if the lifetime was still current and had opened.
    mutating func finish(_ generation: Int, end: ProbeEvent.Change?, members: [String]) -> ProbeEvent? {
        guard generation == group else { return nil }
        group = nil
        allowWrite = false
        guard let end else { return nil }
        return .change(group: generation, kind: end, receivers: members.map { number($0) }, volume: nil, volumeConfirmed: false)
    }
}

// MARK: Manual volume tests

/// A single write with the exact member values shown when the operator authorized it.
struct VolumeWrite: Sendable {
    /// A single receiver or `nil` for a change to the entire group's mean.
    let receiver: String?
    /// The desired level, independent of the value subsequently reported by the sender.
    let target: Float
    /// A reset uses the first retained value, even after a manual reconnect.
    let restoring: Bool
    /// A missing level blocks a reduction. Reset is possible with a known original alone.
    let before: [String: Float]

    /// Reject changes in the affected membership or level before calling a setter.
    /// - Parameters:
    ///   - members: The current package membership.
    ///   - level: Reads the package cache for a member.
    /// - Returns: Whether the write still matches the authorized scope and values.
    /// - Throws: A package read failure before a write is attempted.
    func matches(_ members: [String], level: (String) throws -> Float?) rethrows -> Bool {
        if let receiver {
            guard members.contains(receiver) else { return false }
            if restoring { return true }
        } else if Set(members) != Set(before.keys) {
            return false
        }
        for (identifier, value) in before {
            if try level(identifier) != value { return false }
        }
        return true
    }
}

extension ProbeRun {
    /// Consumes the permission and captures all affected originals before a possibly partial write.
    /// - Parameters:
    ///   - receiver: One receiver, or `nil` for the whole group.
    ///   - levels: The displayed membership including unavailable levels.
    ///   - restoring: Request the saved original for one member. Defaults to a reduction.
    /// - Returns: A validated write or `nil` when the action is unsafe.
    mutating func prepare(_ receiver: String?, levels: [(String, Float?)], restoring: Bool = false) -> VolumeWrite? {
        guard
            group != nil,
            allowWrite
        else {
            return nil
        }
        allowWrite = false
        /// Members affected by this action must still be on screen.
        let affected = levels.filter { receiver == nil || receiver == $0.0 }
        guard !affected.isEmpty else { return nil }
        if restoring {
            guard
                let receiver,
                let original = originals[receiver]
            else {
                return nil
            }
            return VolumeWrite(receiver: receiver, target: original, restoring: true, before: [:])
        }
        /// Retain the full group before the first setter can run.
        var before: [String: Float] = [:]
        for (identifier, level) in affected {
            guard let value = ProbeEvent.level(level) else { return nil }
            before[identifier] = value
        }
        /// A single member's mean is its own level.
        let current = affected.compactMap(\.1).reduce(0, +) / Float(affected.count)
        guard current > 0 else { return nil }
        return VolumeWrite(receiver: receiver, target: max(0, current - Self.decrement), restoring: false, before: before)
    }

    /// Keep recovery levels for attempted writes. A group setter can throw after changing some members.
    /// - Parameters:
    ///   - write: The authorized scope before the first setter call.
    ///   - result: A rejected preflight leaves every receiver untouched.
    mutating func retainOriginals(_ write: VolumeWrite, result: ProbeEvent.Result) {
        guard result != .rejected else { return }
        originals.merge(write.before) { original, _ in original }
    }
}
