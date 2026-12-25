//
//  LWShelfPictures.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreImage/CoreImage.h>
#import "LWShelfPictures.h"
#import "LWPlaybackSession.h"
#import "LWShelfLayout.h"
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
@import LWBooks;

static const CGFloat kSpineRadius = 3;
static const CGFloat kRailWidth = 20;
static const CGFloat kHoleDistance = 50;
static const CGFloat kFloorHeight = 7;
static const CGFloat kFloorShadow = 3;
static const NSInteger kGrainEdge = 160;
/// How dark or light the strongest grain is, from 0 to 1.
static const CGFloat kGrainStrength = 0.035;
static const CGFloat kSignEdge = 22, kSkipEdge = 30;
/// The book whose shadow is painted, as wide as the narrowest one, and how far the shadow reaches beyond it.
static const CGSize kShadowBook = {BOOK_NARROWEST, 160};
static const NSEdgeInsets kShadowRoom = {24, 26, 66, 62};

/// Paints into a new picture. The block counts from the upper left corner in points.
static id Painted(CGSize size, CGFloat scale, NS_NOESCAPE dispatch_block_t paint) {
    let width = (size_t)MAX(1, ceil(size.width * scale)), height = (size_t)MAX(1, ceil(size.height * scale));
    let space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    let context = CGBitmapContextCreate(NULL, width, height, 8, 0, space,
                                        (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    CGContextTranslateCTM(context, 0, height);
    CGContextScaleCTM(context, scale, -scale);

    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:YES];
    paint();
    [NSGraphicsContext restoreGraphicsState];

    let image = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    return CFBridgingRelease(image);
}

static void Fill(NSColor *color, CGRect rect) {
    [color setFill];
    NSRectFillUsingOperation(rect, NSCompositingOperationSourceOver);
}

/// Black or white that changes from one opacity to another along an axis.
static void Fade(CGFloat white, CGFloat from, CGFloat to, CGRect rect, CGFloat angle) {
    let gradient = [[NSGradient alloc] initWithStartingColor:[NSColor colorWithWhite:white alpha:from]
                                                 endingColor:[NSColor colorWithWhite:white alpha:to]];
    [gradient drawInRect:rect angle:angle];
}

/// The gray grain of the fixed spines, the same in every launch.
static NSColor *Grain(void) {
    static NSColor *grain;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        var random = 0x2545F491U;
        let map = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:kGrainEdge pixelsHigh:kGrainEdge
                                                       bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
                                                      colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
        for (NSInteger i = 0; i < kGrainEdge * kGrainEdge; i++) {
            random ^= random << 13; random ^= random >> 17; random ^= random << 5;
            let pixel = map.bitmapData + i / kGrainEdge * map.bytesPerRow + i % kGrainEdge * 4;
            let alpha = (unsigned char)(random % (uint32_t)(kGrainStrength * 255 + 1));
            // Multiplied by alpha, so white is as large as alpha itself.
            pixel[0] = pixel[1] = pixel[2] = random & 0x10000 ? alpha : 0;
            pixel[3] = alpha;
        }
        let image = [[NSImage alloc] initWithSize:NSMakeSize(kGrainEdge, kGrainEdge)];
        [image addRepresentation:map];
        grain = [NSColor colorWithPatternImage:image];
    });
    return grain;
}

static void PaintLeftEdge(CGFloat height, BOOL isDark) {
    let light = isDark ? 0.13 : 0.19;
    Fade(1, 0, light, CGRectMake(1, 0, 3, height), 0);
    Fade(1, light, 0, CGRectMake(4, 0, 9, height), 0);
    Fill([NSColor colorWithWhite:1 alpha:isDark ? 0.16 : 0.24], CGRectMake(0, 0, 1, height));
}

static void PaintRightEdge(CGFloat width, CGFloat height, BOOL isDark) {
    Fade(0, 0, isDark ? 0.24 : 0.17, CGRectMake(width - 12, 0, 11, height), 0);
    Fill([NSColor colorWithWhite:0 alpha:isDark ? 0.41 : 0.29], CGRectMake(width - 1, 0, 1, height));
}

static void PaintEnds(CGFloat width, CGFloat height) {
    Fade(0, 0.12, 0, CGRectMake(0, 0, width, 12), 90);
    Fade(0, 0, 0.11, CGRectMake(0, height - 9, width, 9), 90);
}

@implementation LWShelfPictures

+ (id)pictureWithSize:(CGSize)size scale:(CGFloat)scale paint:(NS_NOESCAPE dispatch_block_t)paint { return Painted(size, scale, paint); }

+ (NSColor *)grain { return Grain(); }

+ (id)spineEdgeWithHeight:(CGFloat)height side:(NSRectEdge)side scale:(CGFloat)scale {
    let isDark = self.isDark;
    let isLeft = side == NSRectEdgeMinX;
    return Painted(CGSizeMake(isLeft ? 13 : 12, height), scale, ^{ isLeft ? PaintLeftEdge(height, isDark) : PaintRightEdge(12, height, isDark); });
}

+ (id)spineEndsWithHeight:(CGFloat)height scale:(CGFloat)scale {
    return Painted(CGSizeMake(4, height), scale, ^{ PaintEnds(4, height); });
}

+ (BOOL)isDark {
    let match = [NSAppearance.currentDrawingAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
    return [match isEqualToString:NSAppearanceNameDarkAqua];
}

+ (id)spineWithSize:(CGSize)size scale:(CGFloat)scale {
    return [self spineWithSize:size color:NSColor.shelfSpineColor scale:scale];
}

+ (id)spineWithSize:(CGSize)size color:(NSColor *)color scale:(CGFloat)scale {
    let isDark = self.isDark;
    let width = size.width, height = size.height;

    return Painted(size, scale, ^{
        [[NSBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, width, height) xRadius:kSpineRadius yRadius:kSpineRadius] addClip];
        Fill(color, CGRectMake(0, 0, width, height));
        Fill(Grain(), CGRectMake(0, 0, width, height));

        PaintLeftEdge(height, isDark);
        PaintRightEdge(width, height, isDark);
        PaintEnds(width, height);
    });
}

+ (id)railWithHeight:(CGFloat)height scale:(CGFloat)scale {
    return Painted(CGSizeMake(kRailWidth, height), scale, ^{
        Fill(NSColor.shelfRailColor, CGRectMake(0, 0, kRailWidth, height));
        for (NSNumber *x in @[@0, @5, @14]) Fill(NSColor.shelfRailLightColor, CGRectMake(x.doubleValue, 0, 1, height));
        for (NSNumber *x in @[@4, @15, @19]) Fill(NSColor.shelfRailShadowColor, CGRectMake(x.doubleValue, 0, 1, height));
        Fade(0, 0.33, 0, CGRectMake(0, 0, 3, height), 0);
        Fade(0, 0, 0.2, CGRectMake(kRailWidth - 2, 0, 2, height), 0);

        for (CGFloat y = kHoleDistance / 2; y < height; y += kHoleDistance) {
            let hole = CGRectMake(kRailWidth / 2, y, 0, 0);
            [NSColor.shelfRailLightColor setFill];
            [[NSBezierPath bezierPathWithOvalInRect:CGRectInset(hole, -3, -3)] fill];
            [NSColor.shelfRailHoleColor setFill];
            [[NSBezierPath bezierPathWithOvalInRect:CGRectInset(hole, -2.2, -2.2)] fill];
        }
    });
}

+ (id)floorWithScale:(CGFloat)scale {
    return Painted(CGSizeMake(4, kFloorShadow + kFloorHeight), scale, ^{
        Fade(0, 0, 0.27, CGRectMake(0, 0, 4, kFloorShadow), 90);
        Fill(NSColor.shelfFloorColor, CGRectMake(0, kFloorShadow, 4, 5));
        let edge = [[NSGradient alloc] initWithStartingColor:NSColor.shelfFloorColor endingColor:NSColor.shelfFloorEdgeColor];
        [edge drawInRect:CGRectMake(0, kFloorShadow + 5, 4, 2) angle:90];
    });
}

+ (id)shadowWithWidth:(CGFloat)width strength:(CGFloat)strength scale:(CGFloat)scale {
    return Painted(CGSizeMake(width, 4), scale, ^{
        Fade(0, strength, strength * 0.4, CGRectMake(0, 0, width * 0.4, 4), 0);
        Fade(0, strength * 0.4, 0, CGRectMake(width * 0.4, 0, width * 0.6, 4), 0);
    });
}

+ (CGRect)frameOfShadowOfBook:(CGSize)size {
    return CGRectMake(-kShadowRoom.left, -kShadowRoom.top, size.width + kShadowRoom.left + kShadowRoom.right, size.height + kShadowRoom.top + kShadowRoom.bottom);
}

+ (CGRect)middleOfBookShadow {
    let size = [self frameOfShadowOfBook:kShadowBook].size;
    return CGRectMake((kShadowRoom.left + kShadowBook.width / 2) / size.width, (kShadowRoom.top + kShadowBook.height / 2) / size.height, 1 / size.width, 1 / size.height);
}

+ (id)bookShadow {
    static id picture;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // One pixel per point is enough for something this soft.
        picture = Painted([self frameOfShadowOfBook:kShadowBook].size, 1, ^{
            let context = NSGraphicsContext.currentContext.CGContext;
            const struct { CGFloat right, down, blur, strength; } shadows[] = {{17, 20, 34, 0.7}, {5, 6, 10, 0.65}};
            for (NSUInteger i = 0; i < sizeof shadows / sizeof *shadows; i++) {
                // The book itself lies far outside, because only its shadow is wanted. The offset counts upward.
                const CGFloat away = 1000;
                let color = CGColorCreateSRGB(0, 0, 0, shadows[i].strength);
                CGContextSetShadowWithColor(context, CGSizeMake(away + shadows[i].right, -shadows[i].down), shadows[i].blur, color);
                CGColorRelease(color);
                Fill(NSColor.blackColor, CGRectMake(kShadowRoom.left - away, kShadowRoom.top, kShadowBook.width, kShadowBook.height));
            }
        });
    });
    return picture;
}

+ (id)lineWithText:(NSString *)text
              font:(NSFont *)font
          tracking:(CGFloat)tracking
             color:(NSColor *)color
           upright:(BOOL)upright
             limit:(CGFloat)limit
             scale:(CGFloat)scale {
    let style = NSMutableParagraphStyle.new;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    let line = [[NSAttributedString alloc] initWithString:text attributes:@{
        NSFontAttributeName: font, NSKernAttributeName: @(tracking), NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: style
    }];
    let length = MIN(limit, ceil(line.size.width) + 1), height = ceil(line.size.height);

    return Painted(upright ? CGSizeMake(height, length) : CGSizeMake(length, height), scale, ^{
        if (upright) {
            let turn = NSAffineTransform.transform;
            [turn translateXBy:height yBy:0];
            [turn rotateByDegrees:90];
            [turn concat];
        }
        [line drawWithRect:CGRectMake(0, 0, length, height)
                   options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine];
    });
}

/// Three quarters of a circle with an arrow at its beginning and the seconds inside, drawn for an edge of 24.
static void DrawSkip(NSColor *color, BOOL isBack) {
    [NSGraphicsContext saveGraphicsState];
    let size = NSAffineTransform.transform;
    [size scaleBy:kSkipEdge / 24];
    [size concat];
    let turn = NSAffineTransform.transform;
    if (!isBack) {
        [turn translateXBy:24 yBy:0];
        [turn scaleXBy:-1 yBy:1];
    }
    let path = NSBezierPath.bezierPath;
    path.lineWidth = 1.8;
    path.lineCapStyle = NSLineCapStyleRound;
    path.lineJoinStyle = NSLineJoinStyleRound;
    [path moveToPoint:NSMakePoint(4, 3)];
    [path lineToPoint:NSMakePoint(4, 8)];
    [path lineToPoint:NSMakePoint(9, 8)];
    [path moveToPoint:NSMakePoint(4.6, 8)];
    [path appendBezierPathWithArcWithCenter:NSMakePoint(12, 12.2) radius:8.5 startAngle:209.6 endAngle:540 - 5.4 clockwise:NO];
    [path transformUsingAffineTransform:turn];
    [path stroke];
    [NSGraphicsContext restoreGraphicsState];

    let seconds = @(isBack ? LWSkipBackTime : LWSkipAheadTime).stringValue;
    let font = [NSFont systemFontOfSize:9.5 weight:NSFontWeightBold];
    let text = [[LWShelfLettering alloc] initWithText:seconds font:font limit:kSkipEdge];
    [text drawAtLeft:(kSkipEdge - text.width) / 2 middle:12.2 * kSkipEdge / 24 color:color];
}

+ (id)sign:(LWShelfSign)sign color:(NSColor *)color scale:(CGFloat)scale {
    let skips = sign == LWShelfSignSkipBack || sign == LWShelfSignSkipAhead;
    if (skips) return Painted(CGSizeMake(kSkipEdge, kSkipEdge), scale, ^{
        [color set];
        DrawSkip(color, sign == LWShelfSignSkipBack);
    });
    return Painted(CGSizeMake(kSignEdge, kSignEdge), scale, ^{
        [color set];
        let path = NSBezierPath.bezierPath;
        path.lineWidth = 2;
        path.lineCapStyle = NSLineCapStyleRound;

        switch (sign) {
            case LWShelfSignPlay:
                [path moveToPoint:NSMakePoint(6.5, 3)];
                [path lineToPoint:NSMakePoint(6.5, 19)];
                [path lineToPoint:NSMakePoint(19, 11)];
                [path closePath];
                [path fill];
                break;
            case LWShelfSignPause:
                [path appendBezierPathWithRoundedRect:NSMakeRect(4, 3, 5, 16) xRadius:1.5 yRadius:1.5];
                [path appendBezierPathWithRoundedRect:NSMakeRect(13, 3, 5, 16) xRadius:1.5 yRadius:1.5];
                [path fill];
                break;
            case LWShelfSignSearch:
                [path appendBezierPathWithOvalInRect:NSMakeRect(3, 3, 13, 13)];
                [path moveToPoint:NSMakePoint(14.5, 14.5)];
                [path lineToPoint:NSMakePoint(20, 20)];
                [path stroke];
                break;
            case LWShelfSignSettings:
                for (NSArray<NSNumber *> *line in @[@[@2, @10, @6], @[@16, @20, @6], @[@2, @6, @16], @[@12, @20, @16]]) {
                    [path moveToPoint:NSMakePoint(line[0].doubleValue, line[2].doubleValue)];
                    [path lineToPoint:NSMakePoint(line[1].doubleValue, line[2].doubleValue)];
                }
                [path appendBezierPathWithOvalInRect:NSMakeRect(10.3, 3.3, 5.4, 5.4)];
                [path appendBezierPathWithOvalInRect:NSMakeRect(6.3, 13.3, 5.4, 5.4)];
                [path stroke];
                break;
            case LWShelfSignPlus:
                [path moveToPoint:NSMakePoint(11, 4.5)];
                [path lineToPoint:NSMakePoint(11, 17.5)];
                [path moveToPoint:NSMakePoint(4.5, 11)];
                [path lineToPoint:NSMakePoint(17.5, 11)];
                [path stroke];
                break;
            case LWShelfSignSkipBack:
            case LWShelfSignSkipAhead: break;
        }
    });
}

+ (id)paleCover:(id)cover {
    static CIContext *context;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ context = [CIContext context]; });
    let image = [CIImage imageWithCGImage:(__bridge CGImageRef)cover];
    let pale = [image imageByApplyingFilter:@"CIColorControls" withInputParameters:@{kCIInputSaturationKey: @0.5}];
    return CFBridgingRelease([context createCGImage:pale fromRect:image.extent]) ?: cover;
}

+ (CGSize)sizeOfPicture:(id)picture scale:(CGFloat)scale {
    let image = (__bridge CGImageRef)picture;
    return CGSizeMake(CGImageGetWidth(image) / scale, CGImageGetHeight(image) / scale);
}

@end
