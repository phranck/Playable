//
//  Created by Frank Gregor on 05.10.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import CoreGraphics
import Foundation

/**
 What a cover's transparent areas turn into, and whether the backend's thumbnail has lost them.

 The backend turns every cover into a 200 pixel JPEG. JPEG has no transparency, so whatever a PNG keeps
 behind its transparent pixels shows instead, and that is black in almost every case. Dark lettering on such
 a cover disappears. The app therefore fills transparency itself, with whichever of white and black the
 motif stands out against.
 */
/// `public` puts this into `PlayableMac-Swift.h`, where `LWImageCache.m` reaches it.
@objc(LWCoverTransparency)
nonisolated public final class CoverTransparency: NSObject {
    /// The share of near-black pixels from which a thumbnail counts as having lost its transparency.
    /// Measured against production: at this share 41 of the 231 covers whose original is not a JPEG
    /// qualify, including all four whose content disappeared and 23 of the 40 with transparency. The
    /// lowest of those four stood at 41%.
    static let lostTransparencyShare = 0.3

    /// The highest channel value a pixel may have and still count as near black. JPEG leaves an area
    /// that was black a few levels above zero.
    static let nearBlackLevel: UInt8 = 16

    /// From this alpha on, a pixel belongs to the motif rather than to what shows behind it.
    static let motifAlpha: UInt8 = 128

    /// Below this mean luminance a motif counts as dark, and gets white behind it.
    static let darkMotifLuminance = 0.5

    /**
     Whether a thumbnail from the backend looks as though its transparency turned black.

     Only a hint: a cover designed on black looks the same. The caller asks only where the original can
     hold transparency at all, and loses no more than one download where the hint is wrong.

     - Parameter thumbnail: The decoded thumbnail.
     - Returns: YES where at least `lostTransparencyShare` of its pixels are near black.
     */
    @objc(mayHaveLostTransparency:)
    public static func mayHaveLostTransparency(_ thumbnail: CGImage) -> Bool {
        guard let pixels = RGBAPixels(of: thumbnail), pixels.count > 0 else {
            return false
        }

        var nearBlack = 0
        pixels.forEach { red, green, blue, _ in
            if max(red, green, blue) <= nearBlackLevel {
                nearBlack += 1
            }
        }

        return Double(nearBlack) / Double(pixels.count) >= lostTransparencyShare
    }

    /**
     The cover with its transparent areas filled.

     White goes behind a dark motif and black behind a light one, judged by the mean luminance of the
     pixels that belong to the motif. A cover with nothing transparent comes back as it is.

     - Parameter image: The decoded cover.
     - Returns: An opaque image, or `image` itself where it has no transparent pixel.
     */
    @objc(filled:)
    public static func filled(_ image: CGImage) -> CGImage {
        guard image.hasAlphaChannel, let pixels = RGBAPixels(of: image) else {
            return image
        }

        var isTransparentAnywhere = false
        var motifLuminance = 0.0
        var motifPixels = 0

        pixels.forEach { red, green, blue, alpha in
            if alpha < UInt8.max {
                isTransparentAnywhere = true
            }

            if alpha >= motifAlpha {
                motifLuminance += luminance(red: red, green: green, blue: blue, premultipliedBy: alpha)
                motifPixels += 1
            }
        }

        guard isTransparentAnywhere else {
            return image
        }

        let motifIsDark = (motifPixels == 0 || motifLuminance / Double(motifPixels) < darkMotifLuminance)
        return image.composited(on: motifIsDark ? white : black) ?? image
    }
}

// MARK: - Private

nonisolated private extension CoverTransparency {
    /// Rec. 709 weights for red, green and blue, on values between zero and one.
    static let luminanceWeights = (red: 0.2126, green: 0.7152, blue: 0.0722)

    static var white: CGColor {
        CGColor(gray: 1, alpha: 1)
    }

    static var black: CGColor {
        CGColor(gray: 0, alpha: 1)
    }

    static func luminance(red: UInt8, green: UInt8, blue: UInt8, premultipliedBy alpha: UInt8) -> Double {
        let opacity = Double(alpha)
        return (luminanceWeights.red * Double(red)
                + luminanceWeights.green * Double(green)
                + luminanceWeights.blue * Double(blue)) / opacity
    }
}

/// An image's pixels as eight-bit red, green, blue and alpha, premultiplied, in sRGB.
nonisolated private struct RGBAPixels {
    private static let bytesPerPixel = 4

    private let bytes: [UInt8]

    var count: Int {
        bytes.count / Self.bytesPerPixel
    }

    init?(of image: CGImage) {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * Self.bytesPerPixel)

        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * Self.bytesPerPixel,
                                          space: CGColorSpace.coverSpace,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
                return false
            }

            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }

        guard drawn else {
            return nil
        }

        self.bytes = bytes
    }

    func forEach(_ body: (_ red: UInt8, _ green: UInt8, _ blue: UInt8, _ alpha: UInt8) -> Void) {
        for offset in stride(from: 0, to: bytes.count, by: Self.bytesPerPixel) {
            body(bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
        }
    }
}

nonisolated private extension CGColorSpace {
    /// Where pixels are read and covers are filled, so a value means the same whatever space a cover
    /// arrives in. The fallback exists because a named space is looked up rather than guaranteed.
    static var coverSpace: CGColorSpace {
        CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }
}

nonisolated private extension CGImage {
    var hasAlphaChannel: Bool {
        switch alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast:
            return false
        default:
            return true
        }
    }

    /// The image drawn over a solid color, without an alpha channel of its own.
    func composited(on background: CGColor) -> CGImage? {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace.coverSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return nil
        }

        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(background)
        context.fill(bounds)
        context.draw(self, in: bounds)
        return context.makeImage()
    }
}
