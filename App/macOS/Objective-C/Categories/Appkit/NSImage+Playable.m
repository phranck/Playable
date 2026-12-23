//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//


#import "NSImage+Playable.h"
#import "NSImage+Tools.h"
#import "NSColor+Playable.h"

@import UniformTypeIdentifiers;
#include <sys/sysctl.h>

// Measure the mark, not the symbol's typographic point size or transparent padding.
static NSImage *LWImageWithInkHeight(CGFloat inkHeight, NSImage * (^imageAtPointSize)(CGFloat)) {
    var pointSize = inkHeight;
    var image = imageAtPointSize(pointSize);
    for (NSUInteger pass = 0; pass < 3; pass++) {
        let measured = NSHeight(image.inkBounds);
        if (measured <= 0.0 || fabs(measured - inkHeight) < 0.25) {
            break;
        }
        pointSize *= inkHeight / measured;
        image = imageAtPointSize(pointSize);
    }
    return image;
}

static NSImage *LWToolbarSymbol(NSString *symbolName, CGFloat inkHeight, NSString *description) {
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:description];
    NSImage *image = [LWImageWithInkHeight(inkHeight, ^NSImage *(CGFloat pointSize) {
        let size = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular];
        let configuration =
            [size configurationByApplyingConfiguration:NSImageSymbolConfiguration.configurationPreferringMonochrome];
        return [symbol imageWithSymbolConfiguration:configuration];
    }) copy];
    // Some symbols switch optical designs between point sizes. Scale the final vector image to
    // remove that remaining jump without changing AppKit's template coloring.
    let measuredHeight = NSHeight(image.inkBounds);
    if (measuredHeight > 0.0) {
        let scale = inkHeight / measuredHeight;
        image.size = NSMakeSize(image.size.width * scale, image.size.height * scale);
    }
    image.template = YES;

    return image;
}

@implementation NSImage (Playable)

// The icon the app actually wears, asked of the system rather than kept as a second copy in the bundle.
// A layered icon is drawn by macOS, so a picture of it stored beside it is a picture of whatever it
// looked like on the day it was stored.
+ (NSImage *)applicationIcon {
    return [NSImage imageNamed:NSImageNameApplicationIcon];
}

+ (NSImage *)currentDeviceImage {
    size_t length = 0;
    if (sysctlbyname("hw.model", NULL, &length, NULL, 0) != 0 || length == 0) return nil;

    char model[length];
    if (sysctlbyname("hw.model", model, &length, NULL, 0) != 0) return nil;

    // Undeclared model tags otherwise produce a generic document icon.
    let type = [UTType typeWithTag:@(model) tagClass:@"com.apple.device-model-code" conformingToType:nil];
    return type.isDeclared ? [NSWorkspace.sharedWorkspace iconForContentType:type] : nil;
}

+ (NSImage *)alertSignInfo {
    return [self _imageWithName:@"alert" size:NSMakeSize(64.0, 64.0) tintColor:nil];
}

+ (NSImage *)alertSignError {
    return [self _imageWithName:@"alert-error" size:NSMakeSize(64.0, 64.0) tintColor:nil];
}

+ (NSImage *)channelPlaceholder {
    return [self _imageWithName:@"channel-placeholder" size:NSMakeSize(256.0, 256.0) tintColor:NSColor.lightGrayColor];
}

+ (NSImage *)toolbarSymbolNamed:(NSString *)symbolName description:(NSString *)description {
    return LWToolbarSymbol(symbolName, kLWToolbarSymbolInkHeight, description);
}

+ (NSImage *)toolbarActionSymbolNamed:(NSString *)symbolName description:(NSString *)description {
    return LWToolbarSymbol(symbolName, 16.0, description);
}

+ (NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName pointSize:(CGFloat)pointSize description:(NSString *)description {
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:description];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", symbolName);
        return nil;
    }

    let sizeConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular];
    let configuration = [sizeConfiguration configurationByApplyingConfiguration:NSImageSymbolConfiguration.configurationPreferringHierarchical];

    return [symbol imageWithSymbolConfiguration:configuration] ?: symbol;
}

// The band a cover's average is brought into before it is used as a tint.
//
// Averaging a picture pulls it towards the middle: the more colours a cover carries, the closer its
// average lands to a mid grey, and a cover that is mostly white or mostly black gives a surface nothing
// can be drawn on. The floor under the colour is what keeps a tint a colour, and the ceiling over the
// brightness is what keeps the marks on the bar legible.
static const CGFloat kTintMinimumSaturation = 0.35;
static const CGFloat kTintMaximumSaturation = 0.85;
static const CGFloat kTintMinimumBrightness = 0.32;
static const CGFloat kTintMaximumBrightness = 0.58;

- (NSColor *)averageColor {
    if (self.size.width <= 0.0 || self.size.height <= 0.0) {
        return nil;
    }

    // One pixel, which is the average of every pixel drawn into it. Cheaper than walking the bitmap and
    // it is Core Graphics doing the arithmetic rather than this.
    let colorSpace = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    let bitmapInfo = (CGBitmapInfo)kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big;
    let context = CGBitmapContextCreate(NULL, 1, 1, 8, 4, colorSpace, bitmapInfo);
    CGColorSpaceRelease(colorSpace);

    if (!context) {
        return nil;
    }

    var imageRect = CGRectMake(0.0, 0.0, self.size.width, self.size.height);
    let image = [self CGImageForProposedRect:&imageRect context:nil hints:nil];
    if (!image) {
        CGContextRelease(context);
        return nil;
    }

    CGContextDrawImage(context, CGRectMake(0.0, 0.0, 1.0, 1.0), image);

    let pixel = (unsigned char *)CGBitmapContextGetData(context);
    let red   = pixel[0] / 255.0;
    let green = pixel[1] / 255.0;
    let blue  = pixel[2] / 255.0;
    CGContextRelease(context);

    let average = [NSColor colorWithSRGBRed:red green:green blue:blue alpha:1.0];

    CGFloat hue = 0.0;
    CGFloat saturation = 0.0;
    CGFloat brightness = 0.0;
    CGFloat alpha = 0.0;
    [average getHue:&hue saturation:&saturation brightness:&brightness alpha:&alpha];

    return [NSColor colorWithHue:hue
                      saturation:MIN(MAX(saturation, kTintMinimumSaturation), kTintMaximumSaturation)
                      brightness:MIN(MAX(brightness, kTintMinimumBrightness), kTintMaximumBrightness)
                           alpha:1.0];
}

- (NSRect)inkBounds {
    let representation = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                 pixelsWide:(NSInteger)ceil(self.size.width)
                                                                 pixelsHigh:(NSInteger)ceil(self.size.height)
                                                              bitsPerSample:8
                                                            samplesPerPixel:4
                                                                   hasAlpha:YES
                                                                   isPlanar:NO
                                                             colorSpaceName:NSDeviceRGBColorSpace
                                                                bytesPerRow:0
                                                               bitsPerPixel:0];
    if (!representation) {
        return NSMakeRect(0.0, 0.0, self.size.width, self.size.height);
    }

    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:representation];
    [self drawInRect:NSMakeRect(0.0, 0.0, self.size.width, self.size.height)];
    [NSGraphicsContext restoreGraphicsState];

    NSInteger left = representation.pixelsWide, right = -1, top = representation.pixelsHigh, bottom = -1;
    for (NSInteger row = 0; row < representation.pixelsHigh; row++) {
        for (NSInteger column = 0; column < representation.pixelsWide; column++) {
            if ([representation colorAtX:column y:row].alphaComponent <= 0.02) {
                continue;
            }

            if (column < left)  left = column;
            if (column > right) right = column;
            if (row < top)      top = row;
            if (row > bottom)   bottom = row;
        }
    }

    if (right < 0) {
        return NSMakeRect(0.0, 0.0, self.size.width, self.size.height);
    }

    // A bitmap counts its rows from the top and an image its coordinates from the bottom.
    return NSMakeRect(left,
                      representation.pixelsHigh - bottom - 1,
                      right - left + 1,
                      bottom - top + 1);
}

+ (NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName inkHeight:(CGFloat)inkHeight color:(NSColor *)color description:(NSString *)description {
    return LWImageWithInkHeight(inkHeight, ^NSImage *(CGFloat pointSize) {
        return [self hierarchicalSymbolNamed:symbolName pointSize:pointSize color:color description:description];
    });
}

+ (NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName pointSize:(CGFloat)pointSize color:(NSColor *)color description:(NSString *)description {
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:description];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", symbolName);
        return nil;
    }

    let sizeConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular];
    let configuration = [sizeConfiguration configurationByApplyingConfiguration:
                         [NSImageSymbolConfiguration configurationWithHierarchicalColor:color]];

    return [symbol imageWithSymbolConfiguration:configuration] ?: symbol;
}

+ (NSImage *)paletteSymbolNamed:(NSString *)symbolName pointSize:(CGFloat)pointSize paletteColors:(NSArray<NSColor *> *)paletteColors description:(NSString *)description {
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:description];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", symbolName);
        return nil;
    }

    let sizeConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular];
    let configuration = [sizeConfiguration configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:paletteColors]];

    return [symbol imageWithSymbolConfiguration:configuration] ?: symbol;
}

// The rim is a stroked circle rather than the symbol smeared behind itself, so it is the same width
// all the way round. Only a shape with a path can be stroked, which is why this takes a plain glyph
// and draws the circle itself instead of asking a `.circle.fill` symbol for one.
//
// The diameter is given rather than worked out from the glyph, because the mark's size is the caller's
// to decide and a glyph that grew a little would otherwise move the whole thing.
+ (NSImage *)circledSymbolNamed:(NSString *)symbolName diameter:(CGFloat)diameter glyphPointSize:(CGFloat)glyphPointSize fillColor:(NSColor *)fillColor rimColor:(NSColor *)rimColor rimWidth:(CGFloat)rimWidth description:(NSString *)description {
    let glyph = [self paletteSymbolNamed:symbolName pointSize:glyphPointSize paletteColors:@[ NSColor.whiteColor ] description:description];
    if (!glyph) {
        return nil;
    }

    // The rim is stroked on the circle's edge, so half of it falls outside and the canvas carries that
    // half as well.
    let canvasEdge = diameter + rimWidth;

    let image = [NSImage imageWithSize:NSMakeSize(canvasEdge, canvasEdge) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        let circle = NSInsetRect(rect, rimWidth / 2.0, rimWidth / 2.0);
        let path = [NSBezierPath bezierPathWithOvalInRect:circle];

        [fillColor setFill];
        [path fill];

        path.lineWidth = rimWidth;
        [rimColor setStroke];
        [path stroke];

        [glyph drawInRect:NSMakeRect(NSMidX(rect) - glyph.size.width / 2.0,
                                     NSMidY(rect) - glyph.size.height / 2.0,
                                     glyph.size.width, glyph.size.height)];

        return YES;
    }];
    image.accessibilityDescription = description;

    return image;
}

+ (NSImage *)outlinedSymbolNamed:(NSString *)symbolName pointSize:(CGFloat)pointSize fillColors:(NSArray<NSColor *> *)fillColors outlineColor:(NSColor *)outlineColor outlineWidth:(CGFloat)outlineWidth description:(NSString *)description {
    let filled = [self paletteSymbolNamed:symbolName pointSize:pointSize paletteColors:fillColors description:description];
    let outline = [self paletteSymbolNamed:symbolName pointSize:pointSize paletteColors:@[ outlineColor ] description:description];
    if (!filled || !outline) {
        return nil;
    }

    // The rim is the symbol itself, drawn in the outline colour once for each direction it has to
    // spread into, with the filled symbol laid over the top. Eight directions is what stops the
    // corners of the rim from being thinner than its sides.
    let offsets = @[
        @(0), @(45), @(90), @(135), @(180), @(225), @(270), @(315)
    ];

    let canvasSize = NSMakeSize(filled.size.width + (2 * outlineWidth), filled.size.height + (2 * outlineWidth));

    return [NSImage imageWithSize:canvasSize flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        let centredRect = NSMakeRect(outlineWidth, outlineWidth, filled.size.width, filled.size.height);

        for (NSNumber *theAngle in offsets) {
            let radians = theAngle.doubleValue * M_PI / 180.0;
            let offsetRect = NSOffsetRect(centredRect, cos(radians) * outlineWidth, sin(radians) * outlineWidth);
            [outline drawInRect:offsetRect];
        }

        [filled drawInRect:centredRect];

        return YES;
    }];
}

// Two fill colours, because the symbol is a thumb inside a filled circle: the thumb takes the first and
// the circle the second. One colour would paint both and the thumb would vanish into the circle.
//
// The rim is what keeps the mark legible, because it sits on cover art of any colour.
+ (NSImage *)subscriptionSymbolNamed:(NSString *)symbolName pointSize:(CGFloat)pointSize description:(NSString *)description {
    return [self outlinedSymbolNamed:symbolName
                           pointSize:pointSize
                          fillColors:@[ NSColor.whiteColor, NSColor.subscriptionColor ]
                        outlineColor:NSColor.badgeOutlineColor
                        outlineWidth:kLWGridItemBadgeOutlineWidth
                         description:description];
}

+ (NSImage *)_imageWithName:(NSString *)imageName size:(NSSize)imageSize tintColor:(NSColor *)tintColor {
    NSImage *_image = [NSImage imageNamed:imageName sizedTo:imageSize];

    if (tintColor) {
        _image = [_image imageTintedWithColor:tintColor];
    }

    return _image;
}

@end
