//
//  LWPlayerPage.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

@class LWShelfHeading;

NS_ASSUME_NONNULL_BEGIN

/// The room at every edge of a page, in points.
FOUNDATION_EXPORT const CGFloat LWPlayerPageMargin;

/**
 What every page of the large player has in common: a heading and contents that scroll below soft edges.

 It scrolls where it is higher than its place. A subclass puts its views on the `sheet` and arranges them in
 `-layoutSheetFrom:width:`.
 */
@interface LWPlayerPage : NSView

/**
 A page without a size.

 @param title Its heading, which VoiceOver says as its name too.
 @return The page.
 */
- (instancetype)initWithTitle:(NSString *)title NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The heading, which gets the focus when the page opens.
@property (nonatomic, readonly) LWShelfHeading *heading;

/// Everything on the page from top to bottom, beginning with the heading.
@property (nonatomic, readonly) NSArray<NSView *> *contents;

/// Whether more of the page lies beyond its upper and its lower edge. Such an edge is soft.
@property (nonatomic, readonly) BOOL goesOnAbove, goesOnBelow;

/// The colors of the podcast, for what is filled on this page.
@property (nonatomic, readonly) NSColor *ground, *ink;

/**
 Fills with the colors of the podcast.

 @param ground The color of the filling.
 @param ink    The lettering on it.
 */
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink NS_REQUIRES_SUPER;

/// Shows the current state. A subclass does so.
- (void)refresh;

@end

/// For subclasses.
@interface LWPlayerPage (Subclass)

/**
 Puts views below the heading.

 @param views The views in the order VoiceOver and the tabulator key follow.
 */
- (void)takeViews:(NSArray<NSView *> *)views;

/**
 Gives the views their places.

 @param top   Where the room below the heading begins.
 @param width The width between the margins.
 @return Where the last view ends.
 */
- (CGFloat)layoutSheetFrom:(CGFloat)top width:(CGFloat)width;

/**
 A line of text in the color of the shelf.

 @param text     The text.
 @param size     Its size in points.
 @param weight   Its weight.
 @param tracking The room added between the letters.
 @return A label in its natural size.
 */
+ (NSTextField *)labelWithText:(NSString *)text size:(CGFloat)size weight:(NSFontWeight)weight tracking:(CGFloat)tracking;

@end

NS_ASSUME_NONNULL_END
