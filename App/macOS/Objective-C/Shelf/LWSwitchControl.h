//
//  LWSwitchControl.h
//  Something that is on or off.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfControl.h"

NS_ASSUME_NONNULL_BEGIN

/// The size of every switch in points.
FOUNDATION_EXPORT const NSSize LWSwitchSize;

/// A switch whose round handle glides from one side to the other. A click, space, return and VoiceOver turn it.
@interface LWSwitchControl : LWShelfControl

/**
 A switch that is off.

 @param name What it switches, for VoiceOver.
 @return The switch in its size.
 */
- (instancetype)initWithName:(NSString *)name NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// Whether it is on. Setting it calls nothing.
@property (nonatomic, getter=isOn) BOOL on;

/// Called after somebody turned it. Used instead of `action`.
@property (nonatomic, copy, nullable) void (^turn)(BOOL isOn);

@end

NS_ASSUME_NONNULL_END
