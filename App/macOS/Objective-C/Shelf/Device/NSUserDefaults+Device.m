//
//  NSUserDefaults+Device.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "NSUserDefaults+Device.h"

static NSString *const kDisplayColor = @"PlayerDisplayColor", *const kStaysInFront = @"PlayerStaysInFront", *const kIsReleased = @"PlayerIsReleased", *const kPlace = @"PlayerPlace";

@implementation NSUserDefaults (Device)

/// A value nobody knows counts as blue.
- (LWPhosphor)displayColor {
    NSInteger value = [self integerForKey:kDisplayColor];
    return value == LWPhosphorWhite || value == LWPhosphorAmber ? value : LWPhosphorBlue;
}

- (void)setDisplayColor:(LWPhosphor)color { [self setInteger:color forKey:kDisplayColor]; }

- (BOOL)playerStaysInFront { return [self boolForKey:kStaysInFront]; }
- (void)setPlayerStaysInFront:(BOOL)stays { [self setBool:stays forKey:kStaysInFront]; }

- (BOOL)playerIsReleased { return [self boolForKey:kIsReleased]; }
- (void)setPlayerIsReleased:(BOOL)isReleased { [self setBool:isReleased forKey:kIsReleased]; }

- (NSValue *)playerPlace {
    NSString *place = [self stringForKey:kPlace];
    return place ? [NSValue valueWithPoint:NSPointFromString(place)] : nil;
}
- (void)setPlayerPlace:(NSValue *)place { [self setObject:place ? NSStringFromPoint(place.pointValue) : nil forKey:kPlace]; }

@end
