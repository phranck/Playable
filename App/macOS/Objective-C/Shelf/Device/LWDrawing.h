//
//  LWDrawing.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// The drawing helpers of the player's device. Every image is drawn with its origin at the top left, y pointing down, in points.
@import AppKit;
@import QuartzCore;

NS_ASSUME_NONNULL_BEGIN

/// How large the device is, in the shelf and outside, compared with the measures it was designed with. It is the largest size that leaves
/// books in sight beside the open speakers in the smallest window of the shelf.
#define LWDeviceScale 0.894
/// A designed measure in the size of the device, in whole points, so that every edge lies on a whole pixel of every screen. What has a
/// middle takes twice its scaled half.
#define LWScaled(points) ((CGFloat)(NSInteger)((points) * LWDeviceScale + 0.5))

/// The pixels per point every image of the device is drawn with.
static const CGFloat LWImageScale = 2;

/// An sRGB color from 0xRRGGBB and an opacity.
NSColor *LWHex(uint32_t hex, CGFloat alpha);
/// Two sRGB values mixed channel by channel, `share` of the second and the rest of the first.
NSColor *LWMix(uint32_t first, uint32_t second, CGFloat share);
/// White or black in an opacity, for light and shade.
NSColor *LWWhite(CGFloat alpha);
NSColor *LWBlack(CGFloat alpha);
/// How much white the line of light has that lies along every edge in the metal.
static const CGFloat LWGlint = 0.1;

/// Draws an image for a layer's contents. The current NSGraphicsContext is the flipped image context.
id LWImage(CGSize size, void (^draw)(CGContextRef context));
/// Gives a layer an image as large as itself, drawn in the layer's own coordinates.
void LWDrawLayer(CALayer *layer, void (^draw)(CGContextRef context));
/// A layer without implicit animations, at a frame, with the image scale set.
CALayer *LWLayer(CGRect frame);
/// Runs changes to layers without implicit animations.
void LWWithoutAnimation(void (^changes)(void));
/// Draws a CGImage upright into a flipped context.
void LWDrawImage(CGContextRef context, CGImageRef image, CGRect rect);

CGPathRef LWRounded(CGRect rect, CGFloat radius);
CGPathRef LWCapsule(CGRect rect);
CGPathRef LWCircle(CGPoint center, CGFloat radius);

/// Fills a path with one color.
void LWFill(CGContextRef context, CGPathRef path, NSColor *color);
/// Fills a path with a linear gradient. `stops` holds NSNumber locations, or nil for even ones.
void LWGradient(CGContextRef context, CGPathRef path, NSArray<NSColor *> *colors, NSArray<NSNumber *> *_Nullable stops, CGPoint from, CGPoint to);
/// Fills a path with a gradient from the top to the bottom of its bounds.
void LWGradientDown(CGContextRef context, CGPathRef path, NSArray<NSColor *> *colors, NSArray<NSNumber *> *_Nullable stops);
/// Fills a path with a radial gradient around a point.
void LWRadial(CGContextRef context, CGPathRef path, NSArray<NSColor *> *colors, NSArray<NSNumber *> *_Nullable stops, CGPoint center, CGFloat radius);
/// The shade the outside of a path casts inward. `radius` is the Gaussian's deviation, as in SwiftUI.
void LWInnerShadow(CGContextRef context, CGPathRef path, NSColor *color, CGFloat dx, CGFloat dy, CGFloat radius);
/// The shadow a path casts, without the path itself.
void LWDropShadow(CGContextRef context, CGPathRef path, NSColor *color, CGFloat dx, CGFloat dy, CGFloat radius);

/// Where a line of text stands to its x position.
typedef NS_ENUM(NSInteger, LWTextAlignment) { LWTextLeft, LWTextCenter, LWTextRight };
/// Draws one line on a baseline. A line wider than `width` ends in an ellipsis; a width of 0 sets no limit.
void LWText(CGContextRef context, NSString *text, NSFont *font, CGFloat tracking, NSColor *color, CGPoint baseline, LWTextAlignment alignment, CGFloat width);

/// JetBrains Mono, the face of the captions.
NSFont *LWCaptionFont(CGFloat size);
/// Barlow Condensed, the narrow face of the podcast's name.
NSFont *LWNameFont(CGFloat size);

NS_ASSUME_NONNULL_END
