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

    /// Server with the registrations.
    let server: PodliveServer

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
        guard let (status, body) = await server.load("classes/Channel/" + channelId,
                                                     query: [URLQueryItem(name: "keys", value: "name,state," + Self.coverField)],
                                                     timeLimit: Self.timeLimit, configuration: configuration),
              let fields = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else { return .unavailable }
        /// Parse answers an unknown object with this code, unlike a wrong address.
        if status == 404, fields["code"] as? Int == 101 { return .missing }
        guard status == 200, let state = fields["state"] as? String else { return .unavailable }
        let cover = (fields[Self.coverField] as? [String: Any])?["url"] as? String
        return .found(state: state, name: fields["name"] as? String, cover: cover.flatMap(URL.init(string:)))
    }
}
