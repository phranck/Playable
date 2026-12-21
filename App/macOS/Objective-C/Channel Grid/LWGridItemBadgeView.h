//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN

/**
 A mark on the corner of a podcast's cover.

 One shape, built once: a coloured area with a rim, sitting in a ring of window backdrop that
 cuts the cover away beneath it, so the mark reads as sitting in a hole in the artwork rather than on
 top of it. All three are the badge's and are made in one place, whatever it is holding.

 The rim is white in the dark appearance and a lighter version of the fill in the light appearance.

 What it holds is the only thing that differs. A badge carries either a symbol, which makes it round,
 or a word, which makes it a capsule, and never both. Both stand the same height, so the ends of a
 capsule are the circle of a symbol badge exactly.

 It is a mark rather than a control, so a click on it reaches the item underneath and selects the
 podcast like a click anywhere else on the cover.
 */
@interface LWGridItemBadgeView : NSVisualEffectView

/**
 A round badge holding a symbol.

 @param symbol Drawn in white on the colour, so a plain monochrome symbol is what belongs here.
 @param color  What the shape is filled with.
 */
- (instancetype)initWithSymbol:(NSImage *)symbol color:(NSColor *)color;

/**
 A capsule holding a word, as wide as that word.

 @param text  What the badge says.
 @param color What the shape is filled with. The word is always white, so this has to carry it.
 */
- (instancetype)initWithText:(NSString *)text color:(NSColor *)color;

- (instancetype)initWithFrame:(NSRect)frameRect NS_UNAVAILABLE;
- (instancetype)init NS_UNAVAILABLE;

/// Whether the badge is meant to be on screen, which a running animation may not have reached yet.
@property (nonatomic, readonly) BOOL wantsToBeVisible;

/**
 Shows or hides the badge by growing it out of its own middle and letting it settle.

 @param visible  Whether the badge belongs on this cover at all.
 @param animated Whether to travel there. A recycled item takes its badge without one, or the grid
                 would pop marks at every row that scrolls past.
 */
- (void)setVisible:(BOOL)visible animated:(BOOL)animated;

/**
 Changes what a capsule says and what colour it is, and its width with them.

 Does nothing to a badge holding a symbol, which has no word to change.

 @param crossover Whether the old word and colour fade into the new ones. A badge that is arriving or
                  leaving is better left to `-setVisible:animated:`, which grows it out of its own
                  middle, since the two animations would otherwise fight.
 */
- (void)setText:(NSString *)text color:(NSColor *)color crossover:(BOOL)crossover;

@end


/**
 What a channel state looks like on a cover.

 Kept beside the badge rather than with the model, because a colour and a word chosen to be read
 together are one decision and belong in one place.
 */
@interface LWGridItemBadgeView (ChannelState)

/// A capsule, hidden until it is given a state. It is as wide as whatever word it is then told.
+ (instancetype)stateBadge;

/// A capsule for any state that is worth saying, showing nothing for `offline` and `undefined`.
- (void)showChannelState:(LWChannelState)state animated:(BOOL)animated;

/// The colour a state is drawn in, or nil where the state is not drawn at all.
+ (nullable NSColor *)colorForChannelState:(LWChannelState)state;

/// What a state is called on screen, or nil where the state is not drawn at all.
+ (nullable NSString *)nameForChannelState:(LWChannelState)state;

@end

NS_ASSUME_NONNULL_END
