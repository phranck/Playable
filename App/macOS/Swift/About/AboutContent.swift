//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import Foundation

/// One of phranck's other projects, as the shelf offers it.
struct AboutProject: Identifiable {
    let name: String
    let summary: String
    let url: URL

    var id: String { name }
}

/**
 Something Playable ships that somebody else wrote.

 `licence` carries the licence's own name rather than a translation of it, because that is what the
 licence is called wherever a reader goes looking for it.
 */
struct AboutComponent: Identifiable {
    let name: String
    let author: String
    let licence: String
    let url: URL?

    /// Set where this component arrives inside another one, so the list can show it a step in.
    let isNested: Bool

    var id: String { name }

    init(name: String, author: String, licence: String, url: URL?, isNested: Bool = false) {
        self.name = name
        self.author = author
        self.licence = licence
        self.url = url
        self.isNested = isNested
    }
}

/// Everything the page about Playable says that is not a measurement.
/// Its texts come from `NSLocalizedString`, because `String(localized:)` does not follow `LWAppLanguage`.
enum AboutContent {

    // MARK: - The app

    /**
     The copyright line, running from the year Podlive started to whatever year it is now.

     The end of the range is worked out rather than written down, because a written one goes stale every
     January and nobody notices until a person reads it. `NSHumanReadableCopyright` in
     `Playable-Info.plist` says the same sentence for Finder's Get Info panel and for the App Store; a
     plist cannot work out a year, so that copy carries a fixed end whilst this one does not. What the
     two must agree on is the holder, and they do.
     */
    static var copyright: String {
        let currentYear = Calendar.current.component(.year, from: Date())
        let years = (currentYear > copyrightStartYear
                     ? "\(copyrightStartYear)-\(currentYear)"
                     : "\(copyrightStartYear)")

        return String(format: NSLocalizedString("Copyright © %@ Frank Gregor. All rights reserved.", comment: "About page: copyright holder, where the placeholder is a year or a range of years"), years)
    }

    /// The marketing version and the build number, as `CFBundleShortVersionString` and
    /// `CFBundleVersion` report them. Both resolve from `MARKETING_VERSION` and
    /// `CURRENT_PROJECT_VERSION` at build time, so this is the one place either is read.
    static var versionLine: String {
        let version = bundleString(forKey: "CFBundleShortVersionString")
        let build = bundleString(forKey: "CFBundleVersion")

        return String(format: NSLocalizedString("Version %@ (%@)", comment: "About page: marketing version and build number"), version, build)
    }

    /**
     phranck's account of how Podlive came about, one entry per paragraph.

     It lives in `AboutStory.md`, one file per language, rather than in `Localizable.strings`. Six
     paragraphs of prose in a strings file are unpleasant to write and worse to translate, whilst a
     Markdown file is neither, and the bundle picks the language on its own.

     Read each time, because the language may change whilst the app runs.
     */
    static var storyParagraphs: [AttributedString] { makeStoryParagraphs() }

    // MARK: - The other projects

    /**
     The other things phranck builds, one entry per project.

     They live in `AboutProjects.md`, one file per language, for the same reason the story does: this
     is prose, and prose is written and translated in a document rather than in a strings file. Adding
     or removing a project is an edit to those two files and to nothing else.

     Read each time, like the story. Where the file is missing the list comes back empty.
     */
    static var projects: [AboutProject] { makeProjects() }

    // MARK: - What Playable ships that somebody else wrote

    /**
     Every third-party component that ends up in the built app, with the holder and the licence its own
     files state.

     Read from `THIRD-PARTY-NOTICES.md`, which is the repository's notices file and ships in the bundle.
     One file answers both readers: a listener looking at the Acknowledgements page, and anybody reading
     the repository to find out what is in the binary. Crediting something is therefore an edit to that
     file and to nothing else.

     Read once. The file is the same in every language and cannot change whilst the app runs.
     */
    static let components: [AboutComponent] = makeNotices(section: softwareSection)

    /**
     The typeface the app draws its own text in.

     The name, the holder and the link come from the notices file like everything else. The licence does
     not: it is a bought one with no public name, so what stands there is a sentence, and a sentence on
     screen is translated. The file states it in English for a reader of the repository, and the page
     shows whichever language the app is running in.
     */
    static var typeface: AboutComponent {
        let licence = NSLocalizedString("Commercial font licence", comment: "About page: how the bundled typeface is licensed")

        guard let entry = typefaceEntry else {
            return AboutComponent(name: "", author: "", licence: licence, url: nil)
        }

        return AboutComponent(name: entry.name, author: entry.author, licence: licence, url: entry.url)
    }
}

// MARK: - Private

private extension AboutContent {
    /// The year Podlive's first release carried, and the start of the copyright range ever since.
    static let copyrightStartYear = 2017

    static let storyName = "AboutStory"

    /**
     Reads the story and splits it where its author put the breaks.

     A blank line separates one paragraph from the next, which is what Markdown means by a paragraph and
     what a person writing the file will do without being told.

     Each paragraph is parsed on its own with `inlineOnlyPreservingWhitespace`, because that is the
     setting under which the links inside a sentence survive whilst the paragraph does not come back
     wrapped in block structure the page has no use for.
     */
    static func makeStoryParagraphs() -> [AttributedString] {
        guard let url = Bundle.main.url(forResource: storyName, withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }

        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)

        return markdown
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .compactMap { try? AttributedString(markdown: $0, options: options) }
    }

    static let projectsName = "AboutProjects"

    /// A project block starts with its name as a Markdown link on a line of its own, and what follows
    /// is the description. `[LMAA](https://lmaa.space)` on one line, the sentences on the next.
    static let projectHeadingPattern = /^\[(.+)\]\((.+)\)$/

    /**
     Reads the projects file and makes one entry per block.

     A blank line separates one project from the next. The first line of a block names the project and
     says where it lives; everything after it is what the page prints under that name. A block that
     does not start that way is left out rather than guessed at, because a half-read project would go
     on screen looking like a finished one.
     */
    static func makeProjects() -> [AboutProject] {
        guard let url = Bundle.main.url(forResource: projectsName, withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }

        return markdown
            .components(separatedBy: "\n\n")
            .compactMap { block in
                let lines = block
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .components(separatedBy: "\n")

                guard let heading = lines.first,
                      let match = heading.wholeMatch(of: projectHeadingPattern),
                      let url = URL(string: String(match.2)) else {
                    return nil
                }

                let summary = lines.dropFirst().joined(separator: " ")

                return AboutProject(name: String(match.1), summary: summary, url: url)
            }
    }

    static let noticesName = "THIRD-PARTY-NOTICES"

    /// The typeface's entry, read once. Its licence is replaced on the way out, which is why this is not
    /// what the page shows.
    static let typefaceEntry: AboutComponent? = makeNotices(section: typefaceSection).first

    /// The heading above the software entries, and the one above the typeface.
    static let softwareSection = "Software"
    static let typefaceSection = "Typeface"

    /// An entry starts with its name as a Markdown link on a line of its own, and the line under it
    /// carries the holder and the licence: `[BigInt](https://…)`, then `Károly Lőrentey · MIT`.
    static let noticeHeadingPattern = /^\[(.+)\]\((.+)\)$/

    /// What separates the holder from the licence on the second line.
    static let noticeSeparator = " · "

    /**
     Reads the notices file and makes one entry per block under the given heading.

     The file is Markdown a person reads, so this takes it the way it is written rather than asking for
     a format of its own. A blank line separates one entry from the next, `## ` starts a section, and an
     entry indented by a couple of spaces arrives inside the one above it, which is how the page knows
     to set it a step in.

     A block that does not start with a Markdown link is left out rather than guessed at. The file's own
     prose is made of such blocks, so this is what keeps the sentences at the top of it off the screen.
     */
    static func makeNotices(section: String) -> [AboutComponent] {
        guard let url = Bundle.main.url(forResource: noticesName, withExtension: "md"),
              let markdown = try? String(contentsOf: url, encoding: .utf8) else {
            return []
        }

        let heading = "## \(section)"
        let blocks = markdown.components(separatedBy: "\n\n")

        guard let start = blocks.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines) == heading }) else {
            return []
        }

        return blocks
            .dropFirst(start + 1)
            .prefix { !$0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("## ") }
            .compactMap { makeNotice(block: $0) }
    }

    /// One entry, or nothing where the block is prose rather than a credit.
    static func makeNotice(block: String) -> AboutComponent? {
        let lines = block
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard lines.count >= 2,
              let match = lines[0].wholeMatch(of: noticeHeadingPattern) else {
            return nil
        }

        let holderAndLicence = lines[1].components(separatedBy: noticeSeparator)
        guard holderAndLicence.count == 2 else {
            return nil
        }

        // The indentation the file carries is what says an entry belongs to the one above it, so it is
        // read before the lines are trimmed.
        let isNested = block.hasPrefix(" ")

        return AboutComponent(name: String(match.1),
                              author: holderAndLicence[0],
                              licence: holderAndLicence[1],
                              url: URL(string: String(match.2)),
                              isNested: isNested)
    }

    static func bundleString(forKey key: String) -> String {
        Bundle.main.object(forInfoDictionaryKey: key) as? String ?? ""
    }
}
