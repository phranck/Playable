//
//  NSColor+Shelf.h
//  The colors of the shelf window in the light and the dark appearance.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Every color Playable adds around the books. Each one follows the appearance it is drawn in.
@interface NSColor (Shelf)

/// Lettering and filled buttons.
@property (class, nonatomic, readonly) NSColor *shelfTextColor;
/// Explanations below a name. As strong as the name itself with "Increase contrast" of macOS.
@property (class, nonatomic, readonly) NSColor *shelfSecondaryTextColor;
/// Lettering on filled buttons.
@property (class, nonatomic, readonly) NSColor *shelfPaperColor;
/// The sheet of an open spine.
@property (class, nonatomic, readonly) NSColor *shelfSheetColor;
/// The fixed spines on the left.
@property (class, nonatomic, readonly) NSColor *shelfSpineColor;
/// What shows in the gaps between the books and above them.
@property (class, nonatomic, readonly) NSColor *shelfBackColor;
/// The aluminum of a rail with its light edges, its shadow edges and its holes.
@property (class, nonatomic, readonly) NSColor *shelfRailColor, *shelfRailLightColor, *shelfRailShadowColor, *shelfRailHoleColor;
/// The floor in front of which the books stand, and its lower edge.
@property (class, nonatomic, readonly) NSColor *shelfFloorColor, *shelfFloorEdgeColor;
/// The frame around what the keyboard would press.
@property (class, nonatomic, readonly) NSColor *shelfFocusColor;

/// The ground of the word that marks a broadcast.
@property (class, nonatomic, readonly) NSColor *shelfBadgeColor;

/**
 A color with one value for each appearance.

 @param light The color in the light appearance as `0xRRGGBB`.
 @param dark  The color in the dark appearance as `0xRRGGBB`.
 @return A color that follows the appearance it is drawn in.
 */
+ (NSColor *)colorWithShelfLight:(uint32_t)light dark:(uint32_t)dark;

/// Found letters on their yellow ground, the same in both appearances.
@property (class, nonatomic, readonly) NSColor *shelfMarkTextColor;

/**
 Lays the yellow ground of found letters into the current view.

 @param left   Where the letters begin. The ground reaches one point further.
 @param right  Where they end.
 @param top    Its upper edge.
 @param height Its height.
 */
+ (void)fillShelfMarkFrom:(CGFloat)left to:(CGFloat)right top:(CGFloat)top height:(CGFloat)height;

/**
 Draws the line between all spines that "Increase contrast" of macOS asks for, or takes it away.

 @param layer The ground of the spine.
 @param color The lettering of the spine, which stands out from its ground.
 */
+ (void)markShelfEdgeOf:(CALayer *)layer color:(NSColor *)color;

/**
 An opaque sRGB color.

 @param value The color as `0xRRGGBB`.
 @return The color.
 */
+ (NSColor *)colorWithShelfValue:(uint32_t)value;

/// How far two opaque colors stand apart, from 1 for the same to 21 for black and white, as WCAG defines it.
- (double)shelfContrastTo:(NSColor *)other;

/**
 This color, moved towards the lettering of the shelf until it stands out as a surface.

 Covers can be as dark as the dark sheet or as light as the light one. Call it whilst drawing, because the
 lettering follows the appearance.

 @param ground The opaque color around the surface.
 @return This color itself where it stands out already.
 */
- (NSColor *)shelfColorStandingOutFrom:(NSColor *)ground;

@end

NS_ASSUME_NONNULL_END
