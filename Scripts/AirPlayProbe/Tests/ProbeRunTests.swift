import Foundation
import XCTest

/// Host tests use synthetic identifiers and never load the AirPlay sender.
final class ProbeRunTests: XCTestCase {
    /// A synthetic name and address must stay out of every event.
    private let first = "Private Speaker 192.0.2.1"
    /// A second synthetic identifier checks that aliases do not follow array positions.
    private let second = "AA:BB:CC:DD:EE:FF"
    /// Two distinct starting levels expose incorrect group recovery.
    private var levels: [(String, Float?)] { [(first, 0.73), (second, 0.15)] }

    /// Reordered discovery, reconnects and late events must preserve the correct receiver and group numbers.
    func testLifetimes() throws {
        /// A run represents one process, including several manual connections.
        var run = ProbeRun()
        XCTAssertEqual([first, second, first].map { run.number($0) }, [1, 2, 1])
        /// Both members share one observer.
        let group = run.join()
        XCTAssertEqual(run.join(), group)
        XCTAssertEqual(run.operation(.join, [second])?.receivers, [2])
        XCTAssertNotNil(run.change(group, .memberLost, [first]))
        XCTAssertNil(run.change(group, .groupDissolved, []))
        /// Cleanup cannot relabel a lost group or produce a second end.
        let loss = try XCTUnwrap(run.finish(group, end: .groupEnded, members: [second]))
        guard case .change(group, .groupEnded, [2], nil, false) = loss else { return XCTFail("Missing loss") }
        XCTAssertNil(run.finish(group, end: .groupDissolved, members: [second]))
        /// This group may have the same members as the abandoned observer.
        let next = run.join()
        XCTAssertGreaterThan(next, group)
        XCTAssertEqual([second, first].map { run.number($0) }, [2, 1])
        XCTAssertNil(run.change(group, .volumeChanged, [first], volume: 0.2))
        XCTAssertNil(run.change(group, .memberLost, [first]))
        XCTAssertNil(run.finish(group, end: .groupEnded, members: [first]))
        XCTAssertEqual(run.group, next)
        /// An intentional shutdown has its own single outcome.
        let close = try XCTUnwrap(run.finish(next, end: .groupDissolved, members: [first]))
        guard case .change(next, .groupDissolved, [1], nil, false) = close else { return XCTFail("Missing close") }
        XCTAssertNil(run.finish(run.join(), end: nil, members: []))
        XCTAssertNil(run.group)
    }

    /// A partial group failure still needs all originals, even after more writes and a manual reconnect.
    func testManualRecovery() throws {
        /// A fresh process has neither permission nor a stored level.
        var run = ProbeRun()
        /// The first test uses both receivers.
        let group = run.join()
        XCTAssertNil(run.prepare(nil, levels: levels))
        run.allowWrite = true
        /// A decrease targets the mean, leaving the two originals distinct.
        let write = try XCTUnwrap(run.prepare(nil, levels: levels))
        XCTAssertEqual(write.target, 0.39, accuracy: 0.00001)
        XCTAssertFalse(run.allowWrite)
        XCTAssertTrue(write.matches([second, first]) { write.before[$0] })
        XCTAssertFalse(write.matches([second]) { write.before[$0] })
        XCTAssertFalse(write.matches([first, second]) { _ in 0 })
        run.retainOriginals(write, result: .rejected)
        XCTAssertTrue(run.originals.isEmpty)
        run.retainOriginals(write, result: .failed)
        XCTAssertEqual(run.originals, [first: 0.73, second: 0.15])
        run.allowWrite = true
        /// A second write cannot replace the original.
        let another = try XCTUnwrap(run.prepare(first, levels: [(first, 0.02)]))
        XCTAssertEqual(another.target, 0)
        run.retainOriginals(another, result: .returned)
        _ = run.finish(group, end: .groupDissolved, members: [first, second])
        _ = run.join()
        XCTAssertNil(run.prepare(first, levels: levels, restoring: true))
        run.allowWrite = true
        /// Reset uses the first retained value regardless of the new cache contents.
        let reset = try XCTUnwrap(run.prepare(first, levels: [(first, nil)], restoring: true))
        XCTAssertEqual(reset.target, 0.73)
        XCTAssertTrue(reset.matches([first]) { _ in nil })
        XCTAssertFalse(reset.matches([second]) { _ in nil })
        XCTAssertFalse(run.allowWrite)
        XCTAssertTrue(ProbeRun().originals.isEmpty)
    }

    /// Missing and invalid readings cannot authorize a reduction or generate a recovery target.
    func testUnavailableValues() {
        /// The observer can revoke permission before the next button press.
        var run = ProbeRun()
        /// This lifetime remains current for all invalid inputs.
        let group = run.join()
        for value: Float? in [nil, .nan, .infinity, -1, 2] {
            run.allowWrite = true
            XCTAssertNil(run.prepare(nil, levels: [(first, 1), (second, value)]))
            XCTAssertFalse(run.allowWrite)
        }
        run.allowWrite = true
        XCTAssertNil(run.prepare(first, levels: levels, restoring: true))
        run.allowWrite = true
        _ = run.change(group, .volumeChanged, [first], volume: 0)
        XCTAssertNil(run.prepare(first, levels: levels))
        XCTAssertTrue(run.originals.isEmpty)
    }

    /// An echo matching the target remains unconfirmed and the JSON contains no source identifiers.
    func testExport() throws {
        /// The same aliases must appear in all four event families.
        var run = ProbeRun()
        /// A single member receives one manual decrease.
        let group = run.join()
        /// Discovery order differs from the later write scope.
        let numbers = [second, first].map { run.number($0) }
        run.allowWrite = true
        /// This operation appears in the intent and completion entries.
        let write = try XCTUnwrap(run.prepare(first, levels: levels))
        /// The target is independent of the recorded cache value.
        let operation = try XCTUnwrap(run.operation(.lowerMember, [first], write: write))
        XCTAssertEqual(operation.receivers, [2])
        XCTAssertEqual(operation.originals, [2: 0.73])
        XCTAssertEqual(operation.target, write.target)
        /// A callback can echo the sender's own write.
        let echo = try XCTUnwrap(run.change(group, .volumeChanged, [first], volume: write.target))
        guard case .change(group, .volumeChanged, [2], write.target, false) = echo else { return XCTFail("Invalid echo") }
        /// A missing cache value preserves the sanitized error.
        let reading = ProbeEvent.Reading(receiver: run.number(first), level: nil, failure: .sessionEnded)
        /// No free text can enter the file through these values.
        let events: [ProbeEvent] = [
            .discovery(browsing: true, count: numbers.count, receivers: numbers, failure: nil, code: nil),
            .requested(operation: operation, remember: false),
            .completed(operation: operation, result: .returned, failure: nil, volumeConfirmed: false),
            echo,
            .sender(group: group, confirmedCount: 1, members: [reading], mean: nil, volumeConfirmed: false, failures: [])
        ]
        /// Encode in memory to keep the application cache out of host tests.
        let json = String(decoding: try JSONEncoder().encode(events), as: UTF8.self)
        XCTAssertFalse(json.contains(first))
        XCTAssertFalse(json.contains(second))
        XCTAssertTrue(json.contains("sessionEnded"))
        XCTAssertFalse(json.contains("\"volumeConfirmed\":true"))
    }
}
