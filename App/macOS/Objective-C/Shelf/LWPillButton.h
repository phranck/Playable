//
//  LWPillButton.h
//  A button with round ends.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfControl.h"

NS_ASSUME_NONNULL_BEGIN

/// The two heights of a pill in points: beside a setting, and as the main button of a page.
FOUNDATION_EXPORT const CGFloat LWPillHeight, LWPillHeightLarge;

/**
 Shows a title, a sign or both, exactly in its middle, and calls its `action`.

 It is created with its natural size, which `intrinsicContentSize` tells again after a change. A narrower one shortens
 its title. Without a title it is a circle and needs an `accessibilityLabel`.
 */
@interface LWPillButton : LWShelfControl

/**
 A pale pill.

 @param title  The title, or an empty text for a sign alone. VoiceOver says it too.
 @param height `LWPillHeight` or `LWPillHeightLarge`.
 @return The button in its natural size.
 */
- (instancetype)initWithTitle:(NSString *)title height:(CGFloat)height NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The title. Setting it changes the `accessibilityLabel` as well.
@property (nonatomic, copy) NSString *title;

/// The letters of the title somebody searched for, on a yellow ground. An empty range, as at first, marks none.
@property (nonatomic) NSRange markedRange;

/// A sign before the title. Only its opacity counts, because it takes the color of the title. Its middle is that of what is
/// seen, not that of the image, whose margins do not count.
@property (nonatomic, strong, nullable) NSImage *icon;

/// The ground and the lettering of a button that stands out. `nil` for a pale one.
@property (nonatomic, strong, nullable) NSColor *fillColor, *letteringColor;

/// Whether what the button stands for is switched on. It is then filled with the color of the text, whatever `fillColor` says.
@property (nonatomic, getter=isChosen) BOOL chosen;

/// The weight of the title whilst the button is not chosen, `LWShelfStrongWeight` by default. The button always has room for the strong one.
@property (nonatomic) NSFontWeight weight;

/**
 Fills the ground in the state the button is in, for a subclass that draws itself.

 @param radius The radius of its corners in points.
 @return The color for what stands on it.
 */
- (NSColor *)drawGroundWithRadius:(CGFloat)radius;

/**
 Draws the sign, for a subclass that draws itself.

 @param middle Where the middle of what is seen of it stands, moved to whole pixels.
 @param color  Its color.
 */
- (void)drawIconAround:(NSPoint)middle color:(NSColor *)color;

@end

NS_ASSUME_NONNULL_END
