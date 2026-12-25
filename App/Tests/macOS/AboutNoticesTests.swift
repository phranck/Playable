//
//  AboutNoticesTests.swift
//  What the About panel credits, read from what ships in the bundle.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

import XCTest

@testable import PlayableMac

/**
 The Acknowledgements page against the notices file.

 The panel reads `THIRD-PARTY-NOTICES.md` out of the bundle, so two things can go wrong without
 anything failing: the file is not copied in, and the panel shows nothing at all; or the file is
 there and the shape it is written in no longer matches what the parser expects, which also shows
 nothing. Either way an app that credits nobody looks exactly like an app that has nothing to credit.
 */
@MainActor
final class AboutNoticesTests: XCTestCase {

    func testTheNoticesFileShipsInsideTheApplication() {
        XCTAssertNotNil(Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "md"),
                        "the notices file is not in the bundle, so the panel can credit nobody")
    }

    func testEveryCreditedComponentArrivesWithAHolderAndALicence() {
        XCTAssertFalse(AboutContent.components.isEmpty, "nothing was read out of the notices file")

        for component in AboutContent.components {
            XCTAssertFalse(component.name.isEmpty)
            XCTAssertFalse(component.author.isEmpty, "\(component.name) names no holder")
            XCTAssertFalse(component.licence.isEmpty, "\(component.name) names no licence")
            XCTAssertNotNil(component.url, "\(component.name) links nowhere")
        }
    }

    func testWhatArrivesInsideAnotherComponentIsMarkedAsSuch() {
        // The indentation in the file is the only thing that says so, and the panel sets those entries
        // a step in. Read flat, the packages AirplayKit brings would read as further dependencies
        // of the app itself.
        let nested = AboutContent.components.filter(\.isNested).map(\.name)

        XCTAssertEqual(nested, ["swift-crypto", "BigInt"])
    }

    func testThePackagesTheApplicationLinksAreAllCredited() {
        // The object files in the build are what actually goes into the binary, and each of these is
        // one of them. Anything linked and uncredited is a licence breach rather than an untidy panel.
        let credited = Set(AboutContent.components.map(\.name))

        for name in ["libextobjc", "Bolts", "Parse SDK for iOS and macOS",
                     "AirplayKit", "swift-crypto", "BigInt", "PlutoVG", "FreeType", "stb"] {
            XCTAssertTrue(credited.contains(name), "\(name) ships and is credited nowhere")
        }
    }

    func testTheTypefaceIsCreditedWithTheLicenceTheAppSpeaksOf() {
        // The name and the holder come from the file; the licence is a sentence rather than a licence
        // name, so it comes from the app's own strings and is translated.
        XCTAssertEqual(AboutContent.typeface.name, "Proxima Nova and Proxima Nova Soft")
        XCTAssertEqual(AboutContent.typeface.author, "Mark Simonson")
        XCTAssertFalse(AboutContent.typeface.licence.isEmpty)
    }
}
