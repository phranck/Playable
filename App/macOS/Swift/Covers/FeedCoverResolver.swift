//
//  Created by Frank Gregor on 05.10.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import Foundation
import Synchronization

/**
 The cover each podcast names in its own feed.

 Podlive's backend takes its covers from StudioLink, where a podcaster sets one up once and rarely looks
 again. The feed is what Apple Podcasts and Spotify read, so that is where a cover is kept current. The
 backend cannot be changed from here, so the app reads the feed itself.

 Only the head of a feed is read, up to its first episode and never more than `maximumHeadLength`. Every
 feed measured names its cover before its first episode, while whole feeds run to ten megabytes.

 Answers are kept on disk, so a launch shows a cover it has seen before at once instead of waiting for
 the feed. Each feed is asked again once per session, behind the answer already given, and a changed
 answer replaces the stored one, which is what the next request for that cover gets. A feed that does not
 answer leaves the stored answer as it is. A feed with no stored answer is waited for no longer than
 `defaultPatience`, and its cover is shown from StudioLink where it takes longer.

 Lookups of one feed that overlap share a single request. The resolver is safe to use from any thread,
 and has to be: the channel list is turned into channels off the main thread, and the live covers are
 fetched from there.
 */
/// `public` puts this into `PlayableMac-Swift.h`, where `LWImageCache.m` reaches it.
@objc(LWFeedCoverResolver)
nonisolated public final class FeedCoverResolver: NSObject, Sendable {
    @objc public static let shared = FeedCoverResolver(store: FeedCoverResolver.defaultStore)

    /// Enough for the head of every feed measured, whose first episode started no later than byte 6242,
    /// and small enough that a feed without episodes costs next to nothing.
    static let maximumHeadLength = 64 * 1024

    /// How long a feed may stay silent before the lookup gives up on it. Nothing on screen waits this
    /// long, because `defaultPatience` ends the wait first.
    static let requestTimeout: TimeInterval = 10

    /// How long a cover with no stored answer waits for its feed before StudioLink's cover is shown
    /// instead. Of the 110 feeds that named a cover, 108 started answering within two seconds and the
    /// median within a quarter of one. The slowest took twelve, because it builds twenty megabytes of feed
    /// on every request.
    static let defaultPatience: Duration = .seconds(2)

    /// Where the answers are kept between launches. Playable's caches, because losing the file costs one
    /// lookup per feed and nothing else.
    static var defaultStore: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: "FeedCovers.plist")
    }

    private let session: URLSession
    private let patience: Duration
    private let store: URL?
    private let state: Mutex<State>

    /// Writes the stored answers one after the other, in the order they changed, so an older list never
    /// lands on top of a newer one.
    private let writer = DispatchQueue(label: "work.layered.playable.feed-covers")

    /**
     A resolver with a cache of its own.

     - Parameters:
       - configuration: How feeds are requested. The tests hand in one whose requests answer from a stub,
         and the app uses `defaultConfiguration` through `shared`.
       - patience: How long `cover(forFeed:)` waits for a feed it has no stored answer for.
       - store: The file answers are kept in between launches, or nil to keep them for the session only.
     */
    init(configuration: URLSessionConfiguration = FeedCoverResolver.defaultConfiguration,
         patience: Duration = FeedCoverResolver.defaultPatience,
         store: URL? = nil) {
        session = URLSession(configuration: configuration)
        self.patience = patience
        self.store = store
        state = Mutex(State(known: Self.readStore(at: store)))
    }

    /// Ephemeral, because a feed's head is read once per session and a cancelled request leaves
    /// nothing worth keeping on disk.
    static var defaultConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = 2 * requestTimeout
        return configuration
    }

    /**
     The cover a feed names for its podcast, for the Objective-C side.

     Written out by hand rather than left to `@objc` on the async method below, because Swift 6.4 crashes
     generating that bridge.

     - Parameters:
       - feedURL: The feed's address as the backend holds it.
       - completion: Called once with the answer, on whatever thread the lookup finished on.
     */
    @objc(coverForFeed:completionHandler:)
    public func cover(forFeed feedURL: URL, completion: @escaping @Sendable (URL?) -> Void) {
        Task {
            completion(await cover(forFeed: feedURL))
        }
    }

    /**
     The cover last known for a feed, without asking the feed.

     - Parameter feedURL: The feed's address as the backend holds it.
     - Returns: The cover's address, or nil where the feed is not known yet or names no cover.
     */
    @objc(knownCoverForFeed:)
    public func knownCover(forFeed feedURL: URL) -> URL? {
        state.withLock { $0.cover(forFeed: feedURL) }
    }

    /**
     The cover a feed names for its podcast.

     - Parameter feedURL: The feed's address as the backend holds it.
     - Returns: The cover's absolute URL, or nil where the feed names no cover, is not a feed, or has no
       stored answer and does not answer within the patience.
     */
    func cover(forFeed feedURL: URL) async -> URL? {
        let (lookup, isKnown) = state.withLock { state in
            (lookupStarting(in: &state, forFeed: feedURL), state.isKnown(feedURL))
        }

        if isKnown {
            return knownCover(forFeed: feedURL)
        }

        return await Self.answer(of: lookup, waitingAtMost: patience)
    }
}

// MARK: - Private

nonisolated private extension FeedCoverResolver {
    /// What a feed's first episode starts with. Reading stops on it, because nothing after it is about
    /// the podcast itself.
    static let episodeMarker = Data("<item".utf8)

    /// What is known about the feeds, and what is still being asked.
    struct State {
        /// Every feed's answer by its address, where an empty string means the feed names no cover. Kept
        /// as strings because that is what the file on disk holds.
        var known: [String: String]

        /// The session's one lookup per feed, which also serves every overlapping request.
        var lookups: [URL: Task<URL?, Never>] = [:]

        func isKnown(_ feedURL: URL) -> Bool {
            known[feedURL.absoluteString] != nil
        }

        func cover(forFeed feedURL: URL) -> URL? {
            guard let answer = known[feedURL.absoluteString], !answer.isEmpty else {
                return nil
            }

            return URL(string: answer)
        }
    }

    /// What one lookup came back with.
    enum Lookup {
        /// The feed was read. Its cover, or nil where it names none or is not a feed.
        case answered(URL?)

        /// The feed could not be read, which says nothing about its cover.
        case unreachable
    }

    /// The session's lookup of a feed, started here the first time it is asked for.
    func lookupStarting(in state: inout State, forFeed feedURL: URL) -> Task<URL?, Never> {
        if let running = state.lookups[feedURL] {
            return running
        }

        let started = Task { await self.refresh(feedURL) }
        state.lookups[feedURL] = started
        return started
    }

    func refresh(_ feedURL: URL) async -> URL? {
        switch await Self.readCover(ofFeed: feedURL, using: session) {
        case .answered(let cover):
            remember(cover, forFeed: feedURL)
            return cover

        case .unreachable:
            return knownCover(forFeed: feedURL)
        }
    }

    func remember(_ cover: URL?, forFeed feedURL: URL) {
        state.withLock { state in
            let answer = cover?.absoluteString ?? ""
            guard state.known[feedURL.absoluteString] != answer else {
                return
            }

            state.known[feedURL.absoluteString] = answer

            // Queued while still holding the lock, which is what keeps the writes in the order the
            // answers changed in.
            if let store {
                let snapshot = state.known
                writer.async { Self.write(snapshot, to: store) }
            }
        }
    }

    static func readStore(at store: URL?) -> [String: String] {
        guard let store, let data = try? Data(contentsOf: store),
              let known = try? PropertyListDecoder().decode([String: String].self, from: data) else {
            return [:]
        }

        return known
    }

    static func write(_ known: [String: String], to store: URL) {
        guard let data = try? PropertyListEncoder().encode(known) else {
            return
        }

        try? FileManager.default.createDirectory(at: store.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: store, options: .atomic)
    }

    static func readCover(ofFeed feedURL: URL, using session: URLSession) async -> Lookup {
        guard let read = try? await readHead(ofFeed: feedURL, using: session) else {
            return .unreachable
        }

        return .answered(FeedCover.url(inFeedHead: read.head, feedURL: read.finalURL))
    }

    /**
     The beginning of a feed, up to its first episode.

     The request is cancelled as soon as enough has arrived, so a feed of ten megabytes costs what its
     first few kilobytes cost.

     - Returns: The bytes read, and the address they came from after redirects.
     - Throws: Whatever the request fails with, or `URLError.badServerResponse` for a status other than
       success, whose body is an error page rather than a feed.
     */
    static func readHead(ofFeed feedURL: URL, using session: URLSession) async throws -> (head: Data, finalURL: URL) {
        let (bytes, response) = try await session.bytes(from: feedURL)
        defer { bytes.task.cancel() }

        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }

        var head = Data()
        for try await byte in bytes {
            head.append(byte)

            if head.count >= maximumHeadLength {
                break
            }

            if byte == episodeMarker.last, head.suffix(episodeMarker.count) == episodeMarker {
                break
            }
        }

        return (head, response.url ?? feedURL)
    }

    /**
     A lookup's answer, or nil once the patience has run out first.

     Waiting is given up, the lookup is not: it goes on in the background and keeps its answer for the
     next ask.
     */
    static func answer(of lookup: Task<URL?, Never>, waitingAtMost patience: Duration) async -> URL? {
        await withCheckedContinuation { continuation in
            let first = FirstAnswer(continuation)

            let timer = Task {
                try? await Task.sleep(for: patience)
                first.give(nil)
            }

            Task {
                first.give(await lookup.value)
                timer.cancel()
            }
        }
    }
}

/// Resumes a waiting caller with whichever of two answers arrives first, and ignores the other.
nonisolated private final class FirstAnswer: Sendable {
    private let continuation: Mutex<CheckedContinuation<URL?, Never>?>

    init(_ continuation: CheckedContinuation<URL?, Never>) {
        self.continuation = Mutex(continuation)
    }

    func give(_ answer: URL?) {
        continuation.withLock { $0.take() }?.resume(returning: answer)
    }
}
