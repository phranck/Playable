//
//  NSUserDefaults+Device.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDotMatrix.h"

NS_ASSUME_NONNULL_BEGIN

/// What the player's device remembers.
@interface NSUserDefaults (Device)

/// The color of all displays, blue at first.
@property (nonatomic) LWPhosphor displayColor;

/// Whether the player outside of the shelf stays in front of all windows. `NO` at first.
@property (nonatomic) BOOL playerStaysInFront;

/// Whether the player stood outside of the shelf the last time. `NO` at first.
@property (nonatomic) BOOL playerIsReleased;

/// The upper left corner of the released player on the screen as an `NSPoint`, or `nil` before the listener moved it for the first time.
@property (nonatomic, copy, nullable) NSValue *playerPlace;

@end

NS_ASSUME_NONNULL_END
