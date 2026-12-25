//
//  LWShelfSoundPage.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

@class LWShelfHeading, LWShelfPlayer, LWShelfSound;

NS_ASSUME_NONNULL_BEGIN

/**
 The page of the player on which the listener chooses where the sound goes, how loud it is and when it ends by itself.

 It scrolls where it is higher than its place.
 */
@interface LWShelfSoundPage : NSView

/**
 A page without a size.

 @param player Knows when the sound stops by itself.
 @param sound  The outputs and their volumes. The page takes over nothing from it, `-refresh` shows it.
 @return The page.
 */
- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The heading, which gets the focus when the page opens.
@property (nonatomic, readonly) LWShelfHeading *heading;

/// Everything on the page from top to bottom, for tests.
@property (nonatomic, readonly) NSArray<NSView *> *contents;

/// Whether more of the page lies beyond its upper and its lower edge. Such an edge is soft.
@property (nonatomic, readonly) BOOL goesOnAbove, goesOnBelow;

/**
 Fills the bars with the colors of the podcast.

 @param ground The color of the filling.
 @param ink    The lettering on it.
 */
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink;

/// Shows the current outputs, volumes and the chosen end. A bar somebody drags stays the same view.
- (void)refresh;

@end

NS_ASSUME_NONNULL_END
