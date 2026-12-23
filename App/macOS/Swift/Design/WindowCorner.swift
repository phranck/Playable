//
//  Created by Frank Gregor on 23.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AppKit

/**
 How hard macOS rounds a window's corners.

 The one place this is answered, for both halves of the app. `LWConstants.m` derives the grid's radii
 from it and the About panel derives its plate from it, and a nested corner is the outer one less the
 distance to it in both cases.

 macOS 27 answers for itself. The two figures below are for the versions that cannot be asked and were
 read off a machine running each of them through `-[NSWindow _cornerRadius]`, which is what the public
 API returns to the point on macOS 27, the one version where the two can be held against each other.

 What is drawn reaches further than the radius, 31.5 against 26 on macOS 26, because the curve is
 continuous rather than a quarter circle. The radius is what concentric arithmetic is built on, so the
 radius is what is written down.
 */
@objc(LWWindowCorner)
public final class WindowCorner: NSObject {
    /// macOS 26 rounds a window carrying a toolbar far harder than a plain one, and this is the plain
    /// figure. Read on 26.6.2, build 25G83.
    private static let radiusOnTwentySixPlain: CGFloat = 16

    /// The same version with a toolbar, unified or not. Playable's main window is one of these; the
    /// About panel is not.
    private static let radiusOnTwentySixWithToolbar: CGFloat = 26

    /// macOS 15 rounds all three the same: plain, with a toolbar, and with a unified toolbar. Read on
    /// 15.7.7, build 24G720.
    private static let radiusOnFifteen: CGFloat = 12
}

// MARK: - API

extension WindowCorner {
    /// The radius of this window's own corners.
    @objc public static func radius(of window: NSWindow) -> CGFloat {
        if #available(macOS 27.0, *),
           let themeFrame = window.contentView?.superview,
           let radii = themeFrame.effectiveCornerRadii {
            return radii.topLeft
        }

        if #available(macOS 26.0, *) {
            return window.toolbar == nil ? radiusOnTwentySixPlain : radiusOnTwentySixWithToolbar
        }

        return radiusOnFifteen
    }

    /// A corner nested inside that one, which is the outer radius less the distance to it. Clamped,
    /// because anything further in than the radius sits past the curve altogether and is square.
    @objc public static func nestedRadius(of window: NSWindow, inset: CGFloat) -> CGFloat {
        max(radius(of: window) - inset, 0)
    }
}
