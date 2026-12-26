//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerTint.h"

#import "NSUserDefaults+Playable.h"

NSString *const LWDidChangePlayerTintNotification = @"LWDidChangePlayerTintNotification";

// Where a colour stops being dark and starts being light, measured the way the eye weighs the three
// channels rather than by their plain average. Above this a mark is drawn in black, below it in white.
static const CGFloat kLightTintLuminance = 0.55;

// How firmly the marks on a tinted player are drawn. Short of the whole, because a label at full strength
// on a coloured surface shouts, and the hover has to have somewhere left to go.
static const CGFloat kForegroundStrength = 0.92;


@interface LWPlayerTint ()
@property (nullable, nonatomic, strong) NSColor *coverColor;
@end

@implementation LWPlayerTint

LW_SINGLETON(sharedTint)

- (instancetype)initSingleton {
    self = [super init];
    if (!self) return nil;

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(announceChange)
                                               name:LWDidChangePlayerTintSettingNotification
                                             object:nil];

    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// MARK: - API

- (void)takeColor:(NSColor *)color {
    if (color == self.coverColor || [color isEqual:self.coverColor]) {
        return;
    }

    self.coverColor = color;

    // A neutral player looks the same with every cover.
    if (NSUserDefaults.standardUserDefaults.tintsMenuBarPlayer) {
        [self announceChange];
    }
}

// MARK: - Custom Accessors

- (NSColor *)color {
    return (NSUserDefaults.standardUserDefaults.tintsMenuBarPlayer ? self.coverColor : nil);
}

- (NSColor *)foregroundColor {
    return [self.hoverForegroundColor colorWithAlphaComponent:kForegroundStrength];
}

- (NSColor *)hoverForegroundColor {
    let color = self.color;
    return (color ? [self markColorForTint:color] : nil);
}

// MARK: - Private

// Black or white, by how bright the colour behind the mark is. The three channels are weighed the way
// the eye weighs them, so a saturated yellow counts as the light colour it looks like rather than as
// the middling one its numbers average to.
- (NSColor *)markColorForTint:(NSColor *)tint {
    let color = [tint colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: tint;
    let luminance = (0.2126 * color.redComponent) + (0.7152 * color.greenComponent) + (0.0722 * color.blueComponent);

    return (luminance > kLightTintLuminance ? NSColor.blackColor : NSColor.whiteColor);
}

- (void)announceChange {
    [NSNotificationCenter.defaultCenter postNotificationName:LWDidChangePlayerTintNotification object:nil];
}

@end
