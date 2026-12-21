//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/**
 A label that travels back and forth where it does not fit.

 A name too long for the room it has is worth reading in full, and cutting it off with an ellipsis is
 what hides exactly the part that tells two podcasts of the same series apart. So it waits, walks to its
 far end, waits again and walks back, slowly enough to read whilst it moves.

 Text that fits stands still. Nothing is animated then, and no display link is running.
 */
@interface LWScrollingLabel : NSView

/** What it says. */
@property (nonatomic, copy) NSString *stringValue;

/**
 Sets the text, fading the old one out and the new one in where asked.

 @param stringValue The new text.
 @param animated    Whether to cross over rather than swap. A bar that is being built passes NO.
 */
- (void)setStringValue:(NSString *)stringValue animated:(BOOL)animated;

/** The font it is set in. */
@property (nonatomic, strong) NSFont *font;

/** The colour it is drawn in. */
@property (nonatomic, strong) NSColor *textColor;

@end

NS_ASSUME_NONNULL_END
