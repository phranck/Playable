//
//  LWPlayerKey.h
//  A button of the player that looks like one of a device.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPillButton.h"

NS_ASSUME_NONNULL_BEGIN

/**
 A pill button drawn as a key with a sign: its edge catches the light, it throws a shadow, and pressed it lies flat.

 Its colors are `fillColor` and `letteringColor`. It shows no title, so it needs an `accessibilityLabel`.
 */
@interface LWPlayerKey : LWPillButton
@end

NS_ASSUME_NONNULL_END
