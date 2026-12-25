//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

import Foundation

/**
 The names of the typeface Playable ships.

 The font files are registered through `ATSApplicationFontsPath` in `Playable-Info.plist`, so a name
 here is only ever as good as a file that plist points at. `NSFont+Playable.m` answers from them.
 */
/// `public` is what puts a type into `PlayableMac-Swift.h`, so in this folder it means exactly one thing:
/// the Objective-C half reaches this. Everything it does not reach stays internal.
@objc(LWPlayableFont)
public final class PlayableFont: NSObject {
    @objc public static let regularName = "ProximaNovaSoft-Regular"
    @objc public static let mediumName = "ProximaNovaSoft-Medium"
}
