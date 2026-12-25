//
//  LWShortcutOverlay.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShortcutBadge.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Shows the badges whilst the command key alone is held.

 They wait for half a second, so nobody who types a shortcut sees them. Any other key and any click end them at once.
 */
@interface LWShortcutOverlay : NSObject

/**
 An overlay without any badge.

 @param layer Takes the badges. Its points are those of the spots.
 @param spots Tells where badges stand right now. It is asked before every frame whilst they are seen, and leaves out what moves.
 @return The overlay.
 */
- (instancetype)initWithLayer:(CALayer *)layer spots:(NSArray<LWShortcutSpot *> *(^)(void))spots NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 Takes a change of the modifier keys.

 @param event The change, or `nil` where the window lost the keyboard.
 */
- (void)modifiersDidChange:(nullable NSEvent *)event;

/// Takes any other key or a click. The badges go, and come back only after a longer wait if the command key stays down.
- (void)keyWasPressed;

/// What is seen right now. Empty unless the command key is held.
@property (nonatomic, copy, readonly) NSArray<LWShortcutSpot *> *shown;

/**
 Whether the command key is still held and no key was pressed since a number of seconds.

 The switcher of macOS and its screenshots take their keys without telling the window. Tests replace it.
 */
@property (nonatomic, copy) BOOL (^isUndisturbed)(NSTimeInterval duration);

/// Whether the badges only fade in, and whether they get a clear edge. Both follow macOS and can be set for tests.
@property (nonatomic) BOOL prefersNoMotion, needsContrast;

@end

NS_ASSUME_NONNULL_END
