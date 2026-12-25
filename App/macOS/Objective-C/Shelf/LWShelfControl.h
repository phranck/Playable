//
//  LWShelfControl.h
//  What all controls of the shelf window have in common.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfHotspot.h"

NS_ASSUME_NONNULL_BEGIN

/**
 A hotspot that draws itself and can be switched off.

 Its corners are half as high as itself, and so is the blue frame of the keyboard. A subclass draws in `drawRect:`
 with the colors of the shelf, which follow the appearance. It is redrawn whenever the pointer changes its look.
 */
@interface LWShelfControl : LWShelfHotspot

/// Whether it can be used. Otherwise it is pale, and neither the pointer nor the keyboard nor VoiceOver changes it. `YES` by default.
@property (nonatomic, getter=isEnabled) BOOL enabled;

/// Whether the pointer rests on it, and whether it presses right now.
@property (nonatomic, readonly, getter=isLit) BOOL lit;
@property (nonatomic, readonly, getter=isPressed) BOOL pressed;

/// "Reduce motion" of macOS. Then nothing glides, and changes dissolve.
@property (nonatomic, readonly) BOOL prefersNoMotion;

/// Draws the control again and lets the old look dissolve into the new one.
- (void)redraw;

/**
 Tells which arrow a key press means.

 @param event The key press.
 @return `1` for right and up, `-1` for left and down, `0` for every other key and with ⌘, ⌥ or ⌃, which belong to the shelf.
 */
+ (NSInteger)stepOfEvent:(NSEvent *)event;

@end

NS_ASSUME_NONNULL_END
