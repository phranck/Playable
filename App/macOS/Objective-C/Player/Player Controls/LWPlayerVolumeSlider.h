//
//  Created by Frank Gregor on 04/04/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWPlayerVolumeSlider;

typedef void (^LWPlayerVolumeSliderAction)(LWPlayerVolumeSlider *slider);

/**
 The player's volume slider.

 A plain `NSSlider` that adds a block to call and a notification to post. It draws nothing of its own,
 so it looks like the slider of whatever macOS is running it: the glass bead on macOS 26 and 27, and
 the older track below that. A slider that drew its own groove would look the same everywhere and like
 none of them.
 */
@interface LWPlayerVolumeSlider : NSSlider

@property (nonatomic, copy) LWPlayerVolumeSliderAction actionHandler;
/// Delivers each tracking value before AppKit sends the next one. The usual player slider keeps
/// its deferred behavior; AirPlay uses this so fast drags do not collapse into the final value.
@property (nonatomic, assign) BOOL deliversActionsImmediately;

@end

FOUNDATION_EXPORT NSString *const LWPlayerVolumeSliderActionNotification;                  // notification object is the LWPlayerVolumeSlider instance, userInfo dictionary is nil
