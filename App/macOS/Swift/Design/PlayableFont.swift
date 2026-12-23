//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import AppKit
import SwiftUI

/**
 The names of the typeface Playable ships.

 The font files are registered through `ATSApplicationFontsPath` in `Playable-Info.plist`, so a name
 here is only ever as good as a file that plist points at. Both halves of the app read these: the
 Objective-C side answers `NSFont+Playable.m` from them rather than keeping a second copy of the same
 three strings, which is why this class is visible over there at all.
 */
/// `public` is what puts a type into `PlayableMac-Swift.h`, so in this folder it means exactly one thing:
/// the Objective-C half reaches this. Everything it does not reach stays internal.
@objc(LWPlayableFont)
public final class PlayableFont: NSObject {
    @objc public static let regularName = "ProximaNovaSoft-Regular"
    @objc public static let mediumName = "ProximaNovaSoft-Medium"
    @objc public static let boldName = "ProximaNovaSoft-Bold"
}

// MARK: - SwiftUI

extension Font {
    /// The app's typeface at its ordinary weight, for running text.
    static func playableRegular(_ size: CGFloat) -> Font {
        .custom(PlayableFont.regularName, fixedSize: size)
    }

    /// The app's typeface one step heavier, for a line that has to carry a little more than the text
    /// around it without becoming a heading.
    static func playableMedium(_ size: CGFloat) -> Font {
        .custom(PlayableFont.mediumName, fixedSize: size)
    }

    /// The app's typeface at its heaviest, for headings.
    static func playableBold(_ size: CGFloat) -> Font {
        .custom(PlayableFont.boldName, fixedSize: size)
    }
}
