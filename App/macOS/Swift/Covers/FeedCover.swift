//
//  Created by Frank Gregor on 05.10.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import Foundation

/**
 Finds the cover a podcast names for itself in the head of its feed.

 Most feeds name it twice: once as `itunes:image`, which Apple Podcasts and everything after it read, and
 once as the older RSS `image` with a `url` inside. The first wins, because it is the one podcasters keep
 current. Episodes carry an `itunes:image` of their own, so only the channel's own elements count.

 What is handed in is only the head of the feed, so the document usually breaks off part way. The parser
 reports that as an error, and whatever it found before that point is the answer.
 */
nonisolated enum FeedCover {
    /// The namespace `itunes:image` belongs to. Matched by namespace rather than by prefix, because the
    /// prefix is whatever the feed binds it to.
    static let itunesNamespace = "http://www.itunes.com/dtds/podcast-1.0.dtd"

    /// The schemes a cover may be loaded over. A feed can name anything at all, and the image cache
    /// hands whatever it gets to URLSession.
    static let loadableSchemes: Set<String> = ["http", "https"]

    /**
     The cover named in the head of a feed.

     - Parameters:
       - head: The first bytes of the feed, which may end in the middle of an element.
       - feedURL: Where the feed was read from, after redirects. A relative cover address is resolved
         against it.
     - Returns: An absolute http or https URL, or nil where the head names no cover or is not a feed.
     */
    static func url(inFeedHead head: Data, feedURL: URL) -> URL? {
        let parser = XMLParser(data: head)
        parser.shouldProcessNamespaces = true

        let reader = FeedHeadReader()
        parser.delegate = reader
        parser.parse()

        for named in [reader.itunesImage, reader.rssImageURL] {
            if let cover = loadableURL(from: named, relativeTo: feedURL) {
                return cover
            }
        }

        return nil
    }
}

// MARK: - Private

nonisolated private extension FeedCover {
    /**
     A cover address as written in a feed, made absolute.

     - Parameters:
       - named: The address exactly as the feed writes it, surrounding whitespace included.
       - feedURL: What a relative address is resolved against.
     - Returns: The absolute URL, or nil where the address is empty or uses a scheme nothing here loads.
     */
    static func loadableURL(from named: String?, relativeTo feedURL: URL) -> URL? {
        guard let trimmed = named?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
              let cover = URL(string: trimmed, relativeTo: feedURL)?.absoluteURL,
              let scheme = cover.scheme?.lowercased(), loadableSchemes.contains(scheme) else {
            return nil
        }

        return cover
    }
}

/**
 Collects the two places a feed names its cover.

 Elements are tracked by their path from the root. An element in a namespace is kept together with that
 namespace, so `googleplay:image` or `itunes:image` are never mistaken for the RSS `image` whose `url` is
 wanted.
 */
nonisolated private final class FeedHeadReader: NSObject, XMLParserDelegate {
    /// The `href` of the channel's `itunes:image`, exactly as written.
    private(set) var itunesImage: String?

    /// The text of the channel's `image/url`, exactly as written.
    private(set) var rssImageURL: String?

    private var path: [String] = []
    private var characters = ""

    private static let itunesImageElement = "{\(FeedCover.itunesNamespace)}image"

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = Self.name(elementName, in: namespaceURI)

        if isInsideChannel, name == Self.itunesImageElement, itunesImage == nil {
            itunesImage = attributeDict["href"]
        }

        path.append(name)
        characters = ""
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?) {
        if isAtRSSImageURL, rssImageURL == nil {
            rssImageURL = characters
        }

        if !path.isEmpty {
            path.removeLast()
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isAtRSSImageURL {
            characters += string
        }
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if isAtRSSImageURL, let string = String(data: CDATABlock, encoding: .utf8) {
            characters += string
        }
    }
}

// MARK: - Private

nonisolated private extension FeedHeadReader {
    /// Directly inside the channel. An episode's elements sit one level deeper, inside its `item`, which
    /// is what keeps an episode's picture from being taken for the podcast's.
    var isInsideChannel: Bool {
        path.count == 2 && path[1] == "channel"
    }

    var isAtRSSImageURL: Bool {
        path.count == 4 && path[1] == "channel" && path[2] == "image" && path[3] == "url"
    }

    static func name(_ elementName: String, in namespaceURI: String?) -> String {
        guard let namespaceURI, !namespaceURI.isEmpty else {
            return elementName
        }

        return "{\(namespaceURI)}\(elementName)"
    }
}
