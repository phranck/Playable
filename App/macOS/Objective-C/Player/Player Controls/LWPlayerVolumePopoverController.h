//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/**
 What stands inside the volume popover.

 A slider between two fixed signposts, and the level written out below it. The icon either side never
 changes: the left one is a speaker with no waves and the right one a speaker with all of them, so
 they say which end of the slider is which rather than repeating what the knob already shows.

 The controller owns no volume of its own. It reads one and reports the other back, so the control in
 the player row stays the single place the level lives, whether or not a popover happens to be open.
 */
@interface LWPlayerVolumePopoverController : NSViewController

/// Where the knob stands, from 0 to 1.
@property (nonatomic, assign) float volume;

/// Called whilst the slider is dragged, with the new level.
@property (nonatomic, copy, nullable) void (^volumeChangeHandler)(float volume);

/**
 Moves the knob to a new level rather than jumping it there.

 Used where the level changed because something else happened, such as a different podcast starting
 with a volume of its own, so it reads as the level moving rather than as the slider being replaced.
 */
- (void)setVolume:(float)volume animated:(BOOL)animated;

@end

NS_ASSUME_NONNULL_END
