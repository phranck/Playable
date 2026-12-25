import UserNotifications
import XCTest

/// Answers a download in memory, so that no test reaches the network.
private final class CoverResponse: URLProtocol {
    /// The path selects the type and size of the answer.
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url else { return }
        let type = url.lastPathComponent == "page" ? "text/html" : "image/png"
        let size = url.lastPathComponent == "large" ? Int(CoverDownload.maximumBytes) + 1 : 16
        let status = url.lastPathComponent == "missing" ? 404 : 200
        let headers = ["Content-Type": type, "Content-Length": String(size)]
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: Data(count: size))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Plays the Podlive server. The registration's name selects the answer.
private final class ServerResponse: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, request.value(forHTTPHeaderField: "X-Parse-Application-Id") == "app" else { return }
        let (status, body) = switch url.lastPathComponent {
        case "show": (200, #"{"state":"live","name":"Freak Show","coverartThumbnail800":{"url":"https://example.com/cover"}}"#)
        case "unknown": (404, #"{"code":101,"error":"Object not found."}"#)
        case "moved": (404, "{}")
        default: (500, "")
        }
        if let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Collects files from the download's own thread.
private final class ReceivedFiles: @unchecked Sendable {
    private let lock = NSLock()
    private var files: [URL] = []
    /// Everything received so far.
    var all: [URL] { lock.withLock { files } }
    func add(_ file: URL) { lock.withLock { files.append(file) } }
}

/// Checks the texts, the sound and the cover of a push without the system's extension process.
@MainActor final class NotificationServiceTests: XCTestCase {
    /// Holds the translations. The tests contain the app's own string catalog.
    private var bundle: Bundle { Bundle(for: NotificationServiceTests.self) }

    /// The listener follows one podcast.
    private let podcasts = ["show": FollowedPodcast(name: "Freak Show", cover: URL(string: "https://example.com/stored"))]
    /// The server confirms the broadcast and has its own cover.
    private let live = BroadcastCheck.Answer.found(state: "live", name: "Server name", cover: URL(string: "https://example.com/cover"))

    /// Builds the backend's payload.
    private func payload(state: String = "live", channel: String = "show") -> [AnyHashable: Any] {
        ["payload": ["channelId": channel, "newState": state, "channelName": "False name", "imageUrl": "https://example.com/false"]]
    }

    /// Builds a push as iCloud sends it.
    private func cloudPush(channel: String) -> [AnyHashable: Any] {
        let alert = ["title-loc-key": "channel_state_title_live", "loc-key": "channel_state_message_live_favorite"]
        let query: [String: Any] = ["af": ["channelId": channel, "podcastId": "show"], "dbs": 2, "fo": 1, "rid": "record",
                                    "sid": "staging.live.1", "zid": "_defaultZone", "zoid": "_defaultOwner"]
        return ["aps": ["alert": alert, "mutable-content": 1], "ck": ["ce": 2, "cid": "iCloud.test", "nid": "1", "qry": query]]
    }

    /// Content as iOS hands it to the extension.
    private func content() -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = "System title"
        content.body = "System text"
        content.sound = UNNotificationSound(named: UNNotificationSoundName("unknown.caf"))
        return content
    }

    func testChosenLanguageReplacesTheTexts() throws {
        var texts = Set<String>()
        for language in ["de", "en", "es", "fr", "tr"] {
            for state in ["live", "preshow"] {
                let announcement = try XCTUnwrap(PushAnnouncement(userInfo: payload(state: state), podcasts: podcasts))
                for answer in [live, .missing] {
                    let content = content()
                    _ = announcement.apply(answer, settings: NotificationSettings(language: language), to: content, bundle: bundle)
                    XCTAssertTrue(content.body.contains("Freak Show"))
                    texts.insert(content.body)
                }
            }
        }
        XCTAssertEqual(texts.count, 15)
    }

    func testSilentModeRemovesTheSound() throws {
        let content = content()
        let announcement = try XCTUnwrap(PushAnnouncement(userInfo: payload(), podcasts: podcasts))
        _ = announcement.apply(live, settings: NotificationSettings(playsSound: false), to: content, bundle: bundle)
        XCTAssertNil(content.sound)
        XCTAssertEqual(content.interruptionLevel, .active)
    }

    func testOnlyBroadcastPushesAreAccepted() {
        XCTAssertNil(PushAnnouncement(userInfo: [:], podcasts: podcasts))
        XCTAssertNil(PushAnnouncement(userInfo: payload(state: "offline"), podcasts: podcasts))
    }

    /// Anybody can write a report, so its texts and its cover never appear.
    func testOnlyTheServerAndTheAppSupplyTextsAndCovers() throws {
        let english = NotificationSettings(language: "en")
        let known = try XCTUnwrap(PushAnnouncement(userInfo: payload(), podcasts: podcasts))
        let unknown = try XCTUnwrap(PushAnnouncement(userInfo: payload(), podcasts: [:]))
        let content = content()
        XCTAssertEqual(known.apply(live, settings: english, to: content, bundle: bundle)?.lastPathComponent, "cover")
        XCTAssertEqual(content.body, "“Freak Show” is now live.")
        XCTAssertEqual(content.sound, .default)
        XCTAssertEqual(known.apply(.unavailable, settings: english, to: content, bundle: bundle)?.lastPathComponent, "stored")
        XCTAssertEqual(content.body, "“Freak Show” is now live.")
        _ = unknown.apply(live, settings: english, to: content, bundle: bundle)
        XCTAssertEqual(content.body, "“Server name” is now live.")
        XCTAssertNil(unknown.apply(.unavailable, settings: english, to: content, bundle: bundle))
        XCTAssertEqual(content.body, "One of your favorites is now live.")
        let unencrypted = BroadcastCheck.Answer.found(state: "live", name: nil, cover: URL(string: "http://example.com/cover"))
        XCTAssertNil(known.apply(unencrypted, settings: english, to: content, bundle: bundle))
    }

    func testWrongReportAppearsQuietly() throws {
        let announcement = try XCTUnwrap(PushAnnouncement(userInfo: payload(), podcasts: podcasts))
        for answer in [.missing, BroadcastCheck.Answer.found(state: "offline", name: nil, cover: nil)] {
            let content = content()
            XCTAssertNil(announcement.apply(answer, settings: NotificationSettings(language: "en"), to: content, bundle: bundle))
            XCTAssertEqual(content.title, "")
            XCTAssertEqual(content.body, "“Freak Show” is not live right now.")
            XCTAssertNil(content.sound)
            XCTAssertEqual(content.interruptionLevel, .passive)
        }
        /// The show can begin before the push for its preshow arrives.
        let preshow = try XCTUnwrap(PushAnnouncement(userInfo: payload(state: "preshow"), podcasts: podcasts))
        XCTAssertTrue(preshow.isConfirmed(by: live))
    }

    /// Reports created again and again during a real broadcast must not keep ringing.
    func testRepeatedStartMakesNoSound() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let history = AnnouncementHistory(defaults: defaults)
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(history.record(["show"], state: "live", at: start))
        XCTAssertFalse(history.record(["show"], state: "preshow", at: start))
        XCTAssertTrue(history.record(["show"], state: "live", at: start + 60))
        XCTAssertFalse(history.record(["show"], state: "live", at: start + 7200))
        /// The Mac app adds all registrations of a podcast, and a push names only one of them.
        XCTAssertFalse(history.record(["first", "second"], state: "live", at: start))
        XCTAssertTrue(history.record(["second"], state: "live", at: start + 60))
        XCTAssertFalse(history.record(["alone"], state: "live", at: start))
        XCTAssertTrue(history.record(["alone", "other"], state: "live", at: start + 60))
        XCTAssertTrue(history.record(["other"], state: "live", at: start + 60))
        let content = content()
        let announcement = try XCTUnwrap(PushAnnouncement(userInfo: payload(), podcasts: podcasts))
        _ = announcement.apply(live, settings: NotificationSettings(), repeated: true, to: content, bundle: bundle)
        XCTAssertNil(content.sound)
        XCTAssertEqual(content.interruptionLevel, .passive)
    }

    /// The app reads the backend's form when the notification is opened. A report for a followed podcast can name a
    /// registration of another one, which then must not open.
    func testCloudPushBecomesAnAnnouncement() throws {
        for channel in ["show", "other"] {
            let announcement = try XCTUnwrap(PushAnnouncement(userInfo: cloudPush(channel: channel), podcasts: podcasts))
            XCTAssertEqual(announcement.state, "live")
            let content = content()
            _ = announcement.apply(live, settings: NotificationSettings(), to: content, bundle: bundle)
            let payload = try XCTUnwrap(content.userInfo["payload"] as? [String: Any])
            XCTAssertEqual(payload["channelId"] as? String, "show")
            XCTAssertEqual(payload["newState"] as? String, "live")
        }
    }

    func testServerAnswers() async throws {
        let backend = ["ParseServerUrl": "https://example.com/parse", "ParseApplicationId": "app", "ParseClientKey": "key"]
        XCTAssertNil(PodliveServer(configuration: ["Backends": [backend.merging(["ParseServerUrl": "http://example.com"]) { $1 }]]))
        let check = BroadcastCheck(server: try XCTUnwrap(PodliveServer(configuration: ["Backends": [backend]])))
        let found = BroadcastCheck.Answer.found(state: "live", name: "Freak Show", cover: URL(string: "https://example.com/cover"))
        for (channel, expected) in [("show", found), ("unknown", .missing), ("../users", .missing), ("moved", .unavailable),
                                    ("broken", .unavailable)] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [ServerResponse.self]
            let answer = await check.answer(for: channel, configuration: configuration)
            XCTAssertEqual(answer, expected, channel)
        }
    }

    /// The extension reads what the app has chosen, also after a change.
    func testMirrorFollowsTheSettings() throws {
        let suites = [UUID().uuidString, UUID().uuidString]
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suites[0]))
        let shared = try XCTUnwrap(UserDefaults(suiteName: suites[1]))
        defer { for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) } }
        XCTAssertEqual(NotificationSettings(defaults: nil), NotificationSettings())
        let settings = LWSettingsPreferences(defaults: defaults)
        settings.language = .french
        let mirror = NotificationSettingsMirror(defaults: defaults, shared: shared)
        XCTAssertEqual(NotificationSettings(defaults: shared), NotificationSettings(language: "fr"))
        settings.language = .turkish
        LWAudioSettingsPreferences(defaults: defaults, preview: nil).setMode(.silent, for: .followed)
        XCTAssertEqual(NotificationSettings(defaults: shared), NotificationSettings(language: "tr", playsSound: false))
        withExtendedLifetime(mirror) {}
    }

    /// The time limit and the download can both deliver, but the system accepts only one call.
    func testContentIsDeliveredOnce() {
        var deliveries = 0
        let delivery = PendingDelivery(content: content()) { _ in deliveries += 1 }
        delivery.deliver()
        delivery.deliver(cover: URL(fileURLWithPath: "/missing.png"))
        XCTAssertEqual(deliveries, 1)
    }

    /// An unknown number must stay `nil`, because zero would remove the one on the icon.
    func testAnnouncementCarriesTheNumberOnlyWithAnAnswer() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        for number in [3, 0, nil] {
            var delivered: UNNotificationContent?
            let delivery = PendingDelivery(content: content()) { delivered = $0 }
            if let number { delivery.setBadge(number, defaults: defaults) }
            delivery.deliver()
            delivery.setBadge(9, defaults: defaults)
            XCTAssertEqual(delivered?.badge as? Int, number)
        }
        XCTAssertFalse(BroadcastCount.record(0, in: defaults))
    }

    /// The server may never answer the count, but the announcement goes out.
    func testSlowCountHoldsNothingBack() async {
        let clock = ContinuousClock()
        let slow = Task { _ = try? await Task.sleep(for: .seconds(30)) }
        let waited = await clock.measure { await slow.finish(within: .milliseconds(100)) }
        XCTAssertLessThan(waited, .seconds(5))
        let quick = Task {}
        await quick.finish(within: .seconds(30))
        XCTAssertFalse(quick.isCancelled)
    }

    func testDownloadAcceptsOnlySmallImages() async throws {
        for (path, accepted) in [("cover", true), ("page", false), ("large", false), ("missing", false)] {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [CoverResponse.self]
            let files = ReceivedFiles()
            let ended = expectation(description: path)
            let url = try XCTUnwrap(URL(string: "https://example.com/" + path))
            _ = CoverDownload.start(url, configuration: configuration) { file in
                if let file { files.add(file) } else { ended.fulfill() }
            }
            await fulfillment(of: [ended], timeout: 5)
            XCTAssertEqual(files.all.map(\.pathExtension), accepted ? ["png"] : [], path)
            for file in files.all { try FileManager.default.removeItem(at: file) }
        }
    }
}
