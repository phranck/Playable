import Foundation

/// Reads from the Podlive server without the Parse SDK, which is too large for an extension and a short wake-up.
struct PodliveServer: Sendable {
    /// Address of the server's interface.
    private let address: URL
    /// Headers that identify the app to the server.
    private let headers: [String: String]

    /**
     Reads the server's access data.
     - Parameter configuration: Content of the app's `Parse.plist`, which has exactly one server.
     - Returns: `nil` if it is incomplete or the server is not encrypted.
     */
    init?(configuration: [String: Any]?) {
        guard let backend = (configuration?["Backends"] as? [[String: Any]])?.first,
              let text = backend["ParseServerUrl"] as? String, let address = URL(string: text), address.scheme == "https",
              let application = backend["ParseApplicationId"] as? String, let key = backend["ParseClientKey"] as? String
        else { return nil }
        self.address = address
        headers = ["X-Parse-Application-Id": application, "X-Parse-Client-Key": key]
    }

    /// Server of the running app, or of the app that contains the running extension. `nil` without access data.
    static var current: PodliveServer? {
        let bundle = Bundle.main.bundleURL
        /// The extension for iPhone lies in the folder `PlugIns` of the app and reads the app's file. The one for the Mac has its own.
        let file = Bundle.main.url(forResource: "Parse", withExtension: "plist")
            ?? bundle.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Parse.plist")
        guard let data = try? Data(contentsOf: file) else { return nil }
        return PodliveServer(configuration: try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    /**
     Sends one request.
     - Parameters:
       - path: Path below the server's address.
       - query: Parameters of the request.
       - timeLimit: Seconds until the request fails.
       - configuration: Session without stored cookies or cache. Tests supply their own.
     - Returns: Status and content of the answer, or `nil` without one.
     */
    func load(_ path: String, query: [URLQueryItem], timeLimit: TimeInterval,
              configuration: URLSessionConfiguration) async -> (status: Int, body: Data)? {
        var request = URLRequest(url: address.appendingPathComponent(path).appending(queryItems: query))
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        configuration.timeoutIntervalForResource = timeLimit
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              let status = (response as? HTTPURLResponse)?.statusCode
        else { return nil }
        return (status, data)
    }
}
