//
//  CoverTransparencyTests.swift
//  What a cover's transparent areas turn into, and when a thumbnail counts as having lost them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

import CoreGraphics
import XCTest

@testable import PlayableMac

/**
 `CoverTransparency` against covers drawn here.

 A wrong background fails nowhere visible: the cover simply shows with its lettering gone, which is the
 state the backend's thumbnails left a cover in and the reason this exists.
 */
final class CoverTransparencyTests: XCTestCase {
    private static let edge = 10

    func testADarkMotifGetsWhiteBehindIt() {
        let cover = Self.image(background: nil, motif: CGColor(gray: 0, alpha: 1))

        let filled = CoverTransparency.filled(cover)

        XCTAssertEqual(Self.gray(of: filled, x: 0, y: 0), 255, "the transparent corner did not turn white")
        XCTAssertEqual(Self.gray(of: filled, x: 5, y: 5), 0, "the motif itself changed")
    }

    func testALightMotifGetsBlackBehindIt() {
        let cover = Self.image(background: nil, motif: CGColor(gray: 1, alpha: 1))

        let filled = CoverTransparency.filled(cover)

        XCTAssertEqual(Self.gray(of: filled, x: 0, y: 0), 0, "the transparent corner did not turn black")
        XCTAssertEqual(Self.gray(of: filled, x: 5, y: 5), 255, "the motif itself changed")
    }

    func testACoverWithNothingTransparentIsLeftAsItIs() {
        let cover = Self.image(background: CGColor(gray: 0.5, alpha: 1), motif: CGColor(gray: 0, alpha: 1))

        XCTAssertTrue(CoverTransparency.filled(cover) === cover)
    }

    func testAThumbnailThatIsMostlyBlackMayHaveLostItsTransparency() {
        // Three of the ten rows are black, which is the share from which the hint holds.
        let thumbnail = Self.image(background: CGColor(gray: 1, alpha: 1), motif: CGColor(gray: 0, alpha: 1),
                                   motifRows: 3)

        XCTAssertTrue(CoverTransparency.mayHaveLostTransparency(thumbnail))
    }

    func testAThumbnailWithLittleBlackKeepsItsThumbnail() {
        let thumbnail = Self.image(background: CGColor(gray: 1, alpha: 1), motif: CGColor(gray: 0, alpha: 1),
                                   motifRows: 2)

        XCTAssertFalse(CoverTransparency.mayHaveLostTransparency(thumbnail))
    }
}

// MARK: - Helpers

private extension CoverTransparencyTests {
    /**
     A square cover with a motif in it.

     - Parameters:
       - background: What fills the cover around the motif, or nil for transparency.
       - motif: The motif's color.
       - motifRows: How many full rows the motif covers from the top. Nil draws a square in the middle
         and leaves the corners to the background.
     */
    static func image(background: CGColor?, motif: CGColor, motifRows: Int? = nil) -> CGImage {
        let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

        if let background {
            context.setFillColor(background)
            context.fill(CGRect(x: 0, y: 0, width: edge, height: edge))
        }

        context.setFillColor(motif)
        if let motifRows {
            context.fill(CGRect(x: 0, y: edge - motifRows, width: edge, height: motifRows))
        } else {
            context.fill(CGRect(x: 3, y: 3, width: 4, height: 4))
        }

        return context.makeImage()!
    }

    /// The gray level of one pixel, counted from the top left.
    static func gray(of image: CGImage, x: Int, y: Int) -> UInt8 {
        let context = CGContext(data: nil, width: edge, height: edge, bitsPerComponent: 8, bytesPerRow: edge,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: edge, height: edge))

        let pixels = context.data!.assumingMemoryBound(to: UInt8.self)
        return pixels[y * edge + x]
    }
}
