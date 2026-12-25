//
//  LWShortcutBadge.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>
#import "LWShortcutMap.h"

NS_ASSUME_NONNULL_BEGIN

/// Where the badge of a shortcut stands.
@interface LWShortcutSpot : NSObject

/**
 A place for a badge.

 @param shortcut  The shortcut.
 @param frame     The place in points of the shelf.
 @param isUpright Whether the keys stand one above the other, for a narrow spine.
 @return The spot.
 */
- (instancetype)initWithShortcut:(LWShortcut *)shortcut frame:(CGRect)frame upright:(BOOL)isUpright NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) LWShortcut *shortcut;
@property (nonatomic, readonly) CGRect frame;
@property (nonatomic, readonly, getter=isUpright) BOOL upright;

@end

/// A small white label with the keys of a shortcut. It looks the same on every color and in both appearances.
@interface LWShortcutBadge : CALayer

/**
 The size a badge needs.

 @param shortcut  The shortcut.
 @param isUpright Whether the keys stand one above the other.
 @return Its size in points.
 */
+ (CGSize)sizeForShortcut:(LWShortcut *)shortcut upright:(BOOL)isUpright;

/**
 Puts the badge to a spot, and paints it where its look does not fit any more.

 Call it again with every change of the place, the display or the contrast. For one shortcut the size of the spot stays the same.

 @param spot           The place and the shortcut.
 @param scale          Pixels per point.
 @param needsContrast  Whether its edge has to be clear, as "Increase contrast" asks for.
 */
- (void)showSpot:(LWShortcutSpot *)spot scale:(CGFloat)scale contrast:(BOOL)needsContrast;

/**
 Lets the badge fade in, once after it was painted.

 @param grows `NO` lets it only fade in, as "Reduce motion" asks for.
 */
- (void)appearGrowing:(BOOL)grows;

@end

NS_ASSUME_NONNULL_END
