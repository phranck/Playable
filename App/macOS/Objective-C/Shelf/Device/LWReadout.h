//
//  LWReadout.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// What the pixel displays show: lines of text that run when they are too long, and the bars of the analyzer.
#import "LWDotMatrix.h"

NS_ASSUME_NONNULL_BEGIN

/// The number of bars of the wide display, and with it of the levels a device keeps.
enum { LWBandCount = 48 };

/// How loud each band is, with its peak mark, each from 0 to 1.
@interface LWLevels : NSObject {
@public
    float bands[LWBandCount], peaks[LWBandCount];
}
/// Whether nothing is left to show.
@property (nonatomic, readonly) BOOL silent;
/// Takes up a reading of the bands from low to high. The stream hands over several at once, so they wait here for their turn.
- (void)take:(NSArray<NSNumber *> *)reading;
/**
 Moves on to a time in seconds, from a clock that never jumps. Bars and marks fall where nothing holds them up.

 @param now      The time.
 @param sounding `NO` drops the waiting readings and lets everything fall to nothing.
 */
- (void)advanceTo:(NSTimeInterval)now sounding:(BOOL)sounding;
@end

/// A line of text in a dot field. A text longer than the line runs through it in whole dots.
@interface LWLine : CALayer
/// A line of `length` dots. `down` turns the lettering by a quarter to the right.
+ (instancetype)lineAtColumn:(NSInteger)column row:(NSInteger)row length:(NSInteger)length face:(LWFace)face down:(BOOL)down;
/// Shows a text. With `still` a long text ends in an ellipsis instead of running.
- (void)show:(NSString *)text tone:(LWTone)tone phosphor:(LWPhosphor)phosphor alignment:(LWTextAlignment)alignment still:(BOOL)still;
@end

/// Draws the bars of the levels, each 3 dots wide with a gap of one, into an area of a picture.
void LWDrawBars(LWDotPicture *picture, LWLevels *levels, NSInteger bars, NSInteger left, NSInteger top, NSInteger rows, BOOL fromTheMiddle);

/// How long the glow of a display takes to pass into another color or brightness.
static const CFTimeInterval LWGlowDuration = 0.25;
/// Lets what a display shows now pass softly into what it is given next, with its color. With reduced motion it changes at once.
void LWGlowOver(CALayer *display);

/// A frame for a display that keeps its corners at every size. The layer reaches `LWFrameRoom` beyond the display.
CALayer *LWDisplayFrame(CGFloat corner);
static const CGFloat LWFrameRoom = LWScaled(3.5);
/// How wide the wall shows around a recess, and around the raised plate of the device.
static const CGFloat LWRecessWall = 1, LWPlateWall = LWScaled(3.5);
/// The wall of the recess around a display with these corners, drawn into the metal. It is in the shade at the upper left and catches the light at the lower right.
void LWDrawRecess(CGContextRef context, CGRect display, CGFloat corner);
/// The wall around a raised front plate: the same as around a recess, with light and shade the other way round.
void LWDrawRaisedEdge(CGContextRef context, CGRect plate, CGFloat corner, CGFloat wall);
/// The shadow the edge of the recess throws onto a display. It lies over the picture and has the display's size.
CALayer *LWDisplayShade(CGFloat corner);
/// A layer whose picture of `side` points keeps its edges and stretches only in its middle.
CALayer *LWStretched(CGFloat side, void (^draw)(CGContextRef context, CGRect bounds));

NS_ASSUME_NONNULL_END
