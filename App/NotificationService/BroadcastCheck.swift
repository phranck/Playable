import Foundation

/// Asks the Podlive server whether a reported broadcast is real, because anybody can create a report in iCloud.
struct BroadcastCheck: Sendable {
    /// What the server says about the podcast.
    enum Answer: Equatable, Sendable {
        /// The registration exists. The values come from the server.
        case found(state: String, name: String?, cover: URL?)
        /// The server knows no such registration.
        case missing
        /// No usable answer, for example without a connection.
        case unavailable
    }

    /// Field with a cover large enough for the opened notification.
    private static let coverField = "coverartThumbnail800"
    /// Leaves enough of the 30 seconds iOS allows for the cover.
    private static let timeLimit: TimeInterval = 8

    /// Address of the server's interface.
    private let server: URL
    /// Headers that identify the app to the server.
    private let headers: [String: String]

    /**
     Reads the server's access data.
     - Parameter configuration: Content of the app's `Parse.plist`, which has exactly one server.
     - Returns: `nil` if it is incomplete or the server is not encrypted.
     */
    init?(configuration: [String: Any]?) {
        guard let backend = (configuration?["Backends"] as? [[String: Any]])?.first,
              let address = backend["ParseServerUrl"] as? String, let server = URL(string: address), server.scheme == "https",
              let application = backend["ParseApplicationId"] as? String, let key = backend["ParseClientKey"] as? String
        else { return nil }
        self.server = server
        headers = ["X-Parse-Application-Id": application, "X-Parse-Client-Key": key]
    }

    /// Check with the access data of the app that contains the extension, `nil` if there are none.
    static var containingApp: BroadcastCheck? {
        /// The extension lies in the folder `PlugIns` of the app.
        let app = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Parse.plist")) else { return nil }
        return BroadcastCheck(configuration: try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /**
     Loads the current state of one registration.
     - Parameters:
       - channelId: Registration to look up.
       - configuration: Session without stored cookies or cache. Tests supply their own.
     - Returns: The server's answer.
     */
    func answer(for channelId: String, configuration: URLSessionConfiguration = .ephemeral) async -> Answer {
        /// A report can contain any text as its registration, which must not lead to another address.
        guard !channelId.isEmpty, channelId.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return .missing }
        var request = URLRequest(url: server.appendingPathComponent("classes/Channel/" + channelId)
            .appending(queryItems: [URLQueryItem(name: "keys", value: "name,state," + Self.coverField)]))
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        configuration.timeoutIntervalForResource = Self.timeLimit
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode,
              let fields = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .unavailable }
        /// Parse answers an unknown object with this code, unlike a wrong address.
        if status == 404, fields["code"] as? Int == 101 { return .missing }
        guard status == 200, let state = fields["state"] as? String else { return .unavailable }
        let cover = (fields[Self.coverField] as? [String: Any])?["url"] as? String
        return .found(state: state, name: fields["name"] as? String, cover: cover.flatMap(URL.init(string:)))
    }
}
