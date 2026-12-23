//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPlayerTint.h"

#import "NSColor+Playable.h"
#import "NSImage+Playable.h"
#import "NSUserDefaults+Playable.h"

NSString *const LWDidChangePlayerTintNotification = @"LWDidChangePlayerTintNotification";

// Where a colour stops being dark and starts being light, measured the way the eye weighs the three
// channels rather than by their plain average. Above this a mark is drawn in black, below it in white.
static const CGFloat kLightTintLuminance = 0.55;

// How firmly the marks on a tinted bar are drawn. Short of the whole, because a label at full strength
// on a coloured surface shouts, and the hover has to have somewhere left to go.
static const CGFloat kForegroundStrength = 0.92;

// The groove of the volume slider, which is the same colour worn down to where it reads as the gap
// behind the filled part rather than as a second mark.

// How bright the colour is taken when it has to be seen against itself.
static const CGFloat kBrightTintBrightness = 0.92;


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

- (void)takeColorFromCover:(NSImage *)cover {
    let color = cover.averageColor;
    if (color == self.coverColor || [color isEqual:self.coverColor]) {
        return;
    }

    self.coverColor = color;

    // Only where it is the cover the bar is following. Under the other two settings the colour of what
    // is playing changes nothing that is drawn.
    if (NSUserDefaults.standardUserDefaults.playerTintMode == LWPlayerTintModeDynamic) {
        [self announceChange];
    }
}

// MARK: - Custom Accessors

- (NSColor *)color {
    switch (NSUserDefaults.standardUserDefaults.playerTintMode) {
        case LWPlayerTintModeNone:
            return nil;

        case LWPlayerTintModeDynamic:
            return self.coverColor;

        case LWPlayerTintModeSystem:
            return NSColor.controlAccentColor;
    }
}

// Bright enough to stand on a surface of the same colour, and still the same colour: the hue is kept,
// the colour in it is kept, and only the brightness is taken to where it reads.
- (NSColor *)brightColor {
    let tint = self.color;
    if (!tint) {
        return nil;
    }

    let color = [tint colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: tint;

    CGFloat hue = 0.0;
    CGFloat saturation = 0.0;
    CGFloat brightness = 0.0;
    CGFloat alpha = 0.0;
    [color getHue:&hue saturation:&saturation brightness:&brightness alpha:&alpha];

    return [NSColor colorWithHue:hue saturation:saturation brightness:kBrightTintBrightness alpha:1.0];
}

// Untinted, the bar keeps the colours it has always drawn in. Tinted, everything on it is drawn in one
// colour, and which one that is -markColor decides.
- (NSColor *)foregroundColor {
    if (!self.color) {
        return NSColor.playerForegroundColor;
    }

    return [self.markColor colorWithAlphaComponent:kForegroundStrength];
}

- (NSColor *)hoverForegroundColor {
    if (!self.color) {
        return NSColor.playerForegroundHoverColor;
    }

    return self.markColor;
}

// MARK: - Private

/**
 What every mark on the bar is drawn in, before any strength is taken off it.

 Three cases, in this order. The accent colour belongs to the system, so what stands on it is the
 system's own text colour, the same one every other control on the machine writes in. A colour taken
 from a cover belongs to nobody, so the marks are either that colour lifted until it reads, where the
 settings ask for it, or plain black or white.
 */
- (NSColor *)markColor {
    let defaults = NSUserDefaults.standardUserDefaults;

    if (defaults.playerTintMode == LWPlayerTintModeSystem) {
        return NSColor.labelColor;
    }

    if (defaults.tintsPlayerDecorations) {
        return self.brightColor;
    }

    return [self markColorForTint:self.color];
}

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
