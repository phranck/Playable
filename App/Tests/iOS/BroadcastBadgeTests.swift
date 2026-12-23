import XCTest

/// Plays the Podlive server for the count. The host selects the answer.
private final class CountResponse: URLProtocol {
    /// Condition of the latest request.
    nonisolated(unsafe) static var condition: String?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        Self.condition = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "where" }?.value
        if host == "offline.example.com" {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        let bodies = [
            "example.com": #"{"results":[{"objectId":"a2","name":"Alpha"},{"objectId":"b","name":"Beta"},{"objectId":"new","name":"Alpha Live"}]}"#,
            "empty.example.com": #"{"results":[]}"#,
        ]
        if let response = HTTPURLResponse(url: url, statusCode: bodies[host] == nil ? 500 : 200, httpVersion: nil, headerFields: nil) {
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        }
        client?.urlProtocol(self, didLoad: Data((bodies[host] ?? #"{"results":[]}"#).utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// A catalog whose requests can fail.
private final class FailingCatalog: LWChannelManager {
    /// Failure of the latest request.
    var failure: NSError?
    override var lastError: Error? { failure }
}

/// The number on the app icon, from the catalog and from the server.
@MainActor final class BroadcastBadgeTests: XCTestCase {
    private var suite = ""
    private var shared: UserDefaults!
    private var catalog: FailingCatalog!
    /// Numbers that reached the icon.
    private var shown: [Int] = []
    /// Requests that wait for the server's answer.
    private var requests: [(NSNumber?) -> Void] = []

    override func setUp() async throws {
        suite = UUID().uuidString
        shared = try XCTUnwrap(UserDefaults(suiteName: suite))
        /// Every test has its own catalog instead of the shared one.
        let empty = try XCTUnwrap(FailingCatalog.perform(NSSelectorFromString("alloc"))).takeUnretainedValue()
        catalog = empty.perform(NSSelectorFromString("initSingleton"))?.takeRetainedValue() as? FailingCatalog
        shown = []
        requests = []
    }

    override func tearDown() async throws {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    /// Creates the badge with a server that answers on request.
    private func badge() -> BroadcastBadge {
        BroadcastBadge(catalog: catalog, shared: shared) { [unowned self] in requests.append($0) } show: { [unowned self] in shown.append($0) }
    }

    /// Describes one registration.
    private func registration(_ id: String, _ name: String, _ state: String, website: String? = nil) -> LWChannel {
        let object = PFObject(className: "Channel")
        object.objectId = id
        object["name"] = name
        object["state"] = state
        if let website { object["websiteUrl"] = website }
        return LWChannel(object: object)!
    }

    /// Publishes registrations the way a finished request does.
    private func publish(_ channels: [LWChannel]) {
        catalog.perform(Selector(("publishChannels:")), with: channels)
        NotificationCenter.default.post(name: .LWCatalogDidFinishLoading, object: catalog)
    }

    /// Builds the count for one of the server's answers.
    private func count(host: String) async throws -> Int? {
        let backend = ["ParseServerUrl": "https://\(host)/parse", "ParseApplicationId": "app", "ParseClientKey": "key"]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CountResponse.self]
        let server = try XCTUnwrap(PodliveServer(configuration: ["Backends": [backend]]))
        return await BroadcastCount(server: server, defaults: shared).value(configuration: configuration)
    }

    /// Several registrations are one podcast. Preshows count, and zero removes the number.
    func testNumberFollowsTheCatalog() {
        let badge = badge()
        NotificationCenter.default.post(name: .LWCatalogDidFinishLoading, object: catalog)
        XCTAssertEqual(shown, [])
        publish([registration("a1", "Alpha", "live"), registration("a2", "Alpha Live", "live"), registration("b", "Beta", "preshow"),
                 registration("c", "Gamma", "offline")])
        XCTAssertEqual(shown, [2])
        publish([registration("a1", "Alpha", "offline"), registration("a2", "Alpha Live", "offline"), registration("b", "Beta", "online")])
        XCTAssertEqual(shown, [2, 0])
        /// Zero again would only clear the notification center.
        NotificationCenter.default.post(name: .LWPushNotificationChannelStateUpdated, object: catalog)
        XCTAssertEqual(shown, [2, 0])
        withExtendedLifetime(badge) {}
    }

    /// The server's answer contains a registration that joined after the app was last open.
    func testServerCountEqualsTheCatalog() async throws {
        let unknown = try await count(host: "example.com")
        XCTAssertNil(unknown)
        let badge = badge()
        publish([registration("a1", "First name", "offline", website: "https://example.com/alpha"),
                 registration("a2", "Alpha", "offline", website: "http://www.example.com/alpha/"), registration("b", "Beta", "offline")])
        let number = try await count(host: "example.com")
        publish([registration("a1", "First name", "offline", website: "https://example.com/alpha"),
                 registration("a2", "Alpha", "live", website: "http://www.example.com/alpha/"), registration("b", "Beta", "live"),
                 registration("new", "Alpha Live", "live")])
        XCTAssertEqual(number, 2)
        XCTAssertEqual(shown.last, number)
        withExtendedLifetime(badge) {}
    }

    func testOnlyAnAnswerCounts() async throws {
        let badge = badge()
        publish([registration("a1", "Alpha", "live")])
        for (host, expected) in [("empty.example.com", 0), ("broken.example.com", nil), ("offline.example.com", nil)] {
            let number = try await count(host: host)
            XCTAssertEqual(number, expected, host)
        }
        withExtendedLifetime(badge) {}
    }

    /// The request names the states itself, so they must be the ones the catalog treats as on air.
    func testRequestAsksForTheCatalogsStates() async throws {
        KnownPodcasts(registrations: [], corrections: nil).store(in: shared)
        _ = try await count(host: "empty.example.com")
        let text = try XCTUnwrap(CountResponse.condition)
        let condition = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        XCTAssertEqual(condition["isEnabled"] as? Bool, true)
        let states = try XCTUnwrap((condition["state"] as? [String: [String]])?["$in"])
        let all = ["preshow", "live", "postshow", "offline", "online", "break", "test"]
        XCTAssertEqual(Set(states), Set(all.filter { registration("a", "Alpha", $0).isLive }))
    }

    /// Pushes arrive in groups. One more request covers everything that came during the first.
    func testRapidPushesShareRequestsAndAreAllAnswered() {
        let badge = badge()
        var answers: [Bool] = []
        for _ in 0..<4 { badge.refresh { answers.append($0) } }
        XCTAssertEqual(requests.count, 1)
        requests[0](3)
        XCTAssertEqual(answers, [true])
        XCTAssertEqual(requests.count, 2)
        requests[1](nil)
        XCTAssertEqual(answers, [true, false, false, false])
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(shown, [3])
    }

    /// The app opens without a connection, and its old catalog knows less than the last push.
    func testFailedLoadKeepsTheNumber() {
        let badge = badge()
        publish([registration("a1", "Alpha", "offline")])
        badge.refresh { _ in }
        requests[0](5)
        catalog.failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        NotificationCenter.default.post(name: .LWCatalogDidFinishLoading, object: catalog)
        XCTAssertEqual(shown, [0, 5])
        catalog.failure = nil
        NotificationCenter.default.post(name: .LWCatalogDidFinishLoading, object: catalog)
        XCTAssertEqual(shown, [0, 5, 0])
    }

    /// iOS drops numbers from before the permission, so the last one is shown again.
    func testNumberAppearsOnceItIsAllowed() {
        let badge = badge()
        badge.showAgain()
        XCTAssertEqual(shown, [])
        publish([registration("a1", "Alpha", "live")])
        badge.showAgain()
        XCTAssertEqual(shown, [1, 1])
    }

    /// The app came to the front while the server was still answering.
    func testLoadedCatalogBeatsAnEarlierRequest() {
        let badge = badge()
        var answered = false
        badge.refresh { answered = $0 }
        publish([registration("a1", "Alpha", "live")])
        requests[0](5)
        XCTAssertTrue(answered)
        XCTAssertEqual(shown, [1])
    }
}
