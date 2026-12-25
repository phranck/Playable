//
//  AboutTexts.swift
//  The texts about Playable for the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

import Foundation

/// A project or a component the way Objective-C reads it.
@objc(LWAboutEntry)
final class AboutEntry: NSObject {
    /// What it is called.
    @objc let name: String
    /// What stands below the name.
    @objc let detail: String
    /// Where it lives, or `nil`.
    @objc let url: URL?
    /// Whether it came with the entry above it.
    @objc let isNested: Bool

    init(name: String, detail: String, url: URL?, isNested: Bool = false) {
        self.name = name
        self.detail = detail
        self.url = url
        self.isNested = isNested
    }
}

/// Hands the texts of `AboutContent` to the shelf, so both interfaces read the same ones.
@objc(LWAboutTexts)
final class AboutTexts: NSObject {
    /// The version and the build number.
    @objc static var versionLine: String { AboutContent.versionLine }

    /// The holder of the copyright with the years.
    @objc static var copyright: String { AboutContent.copyright }

    /// How Playable came about, one entry for each paragraph. Links carry `NSLinkAttributeName`.
    @objc static var story: [NSAttributedString] { AboutContent.storyParagraphs.map { NSAttributedString($0) } }

    /// The other projects.
    @objc static var projects: [AboutEntry] {
        AboutContent.projects.map { AboutEntry(name: $0.name, detail: $0.summary, url: $0.url) }
    }

    /// Everything others wrote, and the typeface at the end.
    @objc static var thanks: [AboutEntry] {
        (AboutContent.components + [AboutContent.typeface]).filter { !$0.name.isEmpty }.map {
            AboutEntry(name: $0.name, detail: "\($0.author) · \($0.licence)", url: $0.url, isNested: $0.isNested)
        }
    }
}
