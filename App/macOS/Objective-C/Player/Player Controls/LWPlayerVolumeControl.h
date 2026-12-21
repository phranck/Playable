//
//  Created by Frank Gregor on 04/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWBaseButton.h"

NS_ASSUME_NONNULL_BEGIN

/**
 The volume, as the player row shows it.

 A button like the two beside it, in the same size and the same style, carrying a speaker. It says
 nothing about how loud anything is: clicking it opens a popover above with the slider in it, and that
 popover says the level with a knob and a number.

 The level lives here rather than in the popover, because the popover is built when it is first needed
 and exists only whilst it is open.
 */
@interface LWPlayerVolumeControl : LWBaseButton

/// Where the level stands, from 0 to 1. Setting it reaches any open popover.
@property (nonatomic, assign) float volume;

/// Called whilst somebody drags the slider, with the new level.
@property (nonatomic, copy, nullable) void (^volumeChangeHandler)(float volume);

/**
 Moves to a new level rather than jumping to it.

 Used where the level changed because something else happened, such as a different podcast starting
 with a volume of its own. Nothing in the row shows the level, so this is only visible whilst the
 popover is open, and it does nothing otherwise.
 */
- (void)setVolume:(float)volume animated:(BOOL)animated;

@end

NS_ASSUME_NONNULL_END
