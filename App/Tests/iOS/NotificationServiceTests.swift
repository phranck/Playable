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

    /// Builds the backend's payload.
    private func payload(state: String = "live", cover: String = "https://example.com/cover") -> [AnyHashable: Any] {
        ["payload": ["channelId": "show", "newState": state, "channelName": "Freak Show", "imageUrl": cover]]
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
        let live = try XCTUnwrap(PushAnnouncement(userInfo: payload()))
        let preshow = try XCTUnwrap(PushAnnouncement(userInfo: payload(state: "preshow")))
        var texts = Set<String>()
        for language in ["de", "en", "es", "fr", "tr"] {
            for announcement in [live, preshow] {
                let content = content()
                announcement.apply(NotificationSettings(language: language), to: content, bundle: bundle)
                XCTAssertNotEqual(content.title, "System title")
                XCTAssertTrue(content.body.contains("Freak Show"))
                texts.insert(content.body)
            }
        }
        XCTAssertEqual(texts.count, 10)
    }

    func testSystemOrUnknownLanguageKeepsTheTexts() throws {
        let announcement = try XCTUnwrap(PushAnnouncement(userInfo: payload()))
        for language in [nil, "xx"] {
            let content = content()
            announcement.apply(NotificationSettings(language: language), to: content, bundle: bundle)
            XCTAssertEqual(content.title, "System title")
            XCTAssertEqual(content.body, "System text")
            XCTAssertEqual(content.sound, .default)
        }
    }

    func testSilentModeRemovesTheSound() throws {
        let content = content()
        try XCTUnwrap(PushAnnouncement(userInfo: payload())).apply(NotificationSettings(playsSound: false), to: content, bundle: bundle)
        XCTAssertNil(content.sound)
    }

    func testOnlyBroadcastPushesAndEncryptedCoversAreAccepted() {
        XCTAssertNil(PushAnnouncement(userInfo: [:]))
        XCTAssertNil(PushAnnouncement(userInfo: payload(state: "offline")))
        XCTAssertNotNil(PushAnnouncement(userInfo: payload())?.cover)
        for address in ["http://example.com/cover", "file:///cover", ""] {
            let announcement = PushAnnouncement(userInfo: payload(cover: address))
            XCTAssertNotNil(announcement)
            XCTAssertNil(announcement?.cover)
        }
    }

    /// iCloud sends the reported fields in its own form, and the app reads the backend's when it is opened.
    func testCloudPushBecomesAnAnnouncement() throws {
        let alert: [String: Any] = ["title-loc-key": "channel_state_title_live", "loc-key": "channel_state_message_live",
                                    "loc-args": ["Freak Show"]]
        let fields = ["channelId": "show", "coverStart": "https://example.com/", "coverEnd": "cover"]
        let query: [String: Any] = ["af": fields, "dbs": 2, "fo": 1, "rid": "record", "sid": "staging.live.1",
                                    "zid": "_defaultZone", "zoid": "_defaultOwner"]
        let push: [AnyHashable: Any] = ["aps": ["alert": alert, "mutable-content": 1],
                                        "ck": ["ce": 2, "cid": "iCloud.test", "nid": "1", "qry": query]]
        let announcement = try XCTUnwrap(PushAnnouncement(userInfo: push))
        XCTAssertEqual(announcement.state, "live")
        XCTAssertEqual(announcement.name, "Freak Show")
        XCTAssertEqual(announcement.cover?.absoluteString, "https://example.com/cover")
        let content = content()
        announcement.apply(NotificationSettings(), to: content, bundle: bundle)
        let payload = try XCTUnwrap(content.userInfo["payload"] as? [String: Any])
        XCTAssertEqual(payload["channelId"] as? String, "show")
        XCTAssertEqual(payload["newState"] as? String, "live")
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
