//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWScrollingLabel.h"
#import "NSTextField+Tools.h"

// How fast the text walks, in points per second. Slow enough to read whilst it is moving, which is the
// whole reason it moves rather than being cut off.
static const CGFloat kTravelSpeed = 18.0;

// How long it stands still at each end. Long enough to read the beginning of a name before it sets off,
// and to take in the end of it before it comes back.
static const NSTimeInterval kEndPause = 2.0;

// How long the old text takes to give way to the new one.
static const NSTimeInterval kCrossfadeDuration = 0.15;

@interface LWScrollingLabel () {
    CADisplayLink *_displayLink;
}
@property (nonatomic, strong) NSTextField *textField;
@property (nonatomic, assign) CFTimeInterval travelBegan;
@end

@implementation LWScrollingLabel

- (instancetype)init {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;

    // Nothing may show beyond the room the label has, which is what makes the far end of a long name
    // arrive rather than simply being there.
    self.clipsToBounds = YES;

    // Positioned by its frame rather than by constraints, because moving it is the point.
    let textField = NSTextField.playableLabel;
    textField.translatesAutoresizingMaskIntoConstraints = YES;
    textField.lineBreakMode = NSLineBreakByClipping;
    textField.maximumNumberOfLines = 1;
    self.textField = textField;
    [self addSubview:textField];

    return self;
}

- (void)dealloc {
    [self stopTravelling];
}

// MARK: - NSView

- (void)layout {
    [super layout];

    [self.textField sizeToFit];
    [self placeTextAtOffset:[self currentOffset]];
    [self startOrStopTravelling];
}

// A label out of its window is a label nobody is reading, and a display link running for it would draw
// every frame of a journey nobody sees.
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];

    [self startOrStopTravelling];
}

// The room it is given is decided by whatever holds it, so it asks for none of its own in width. Its
// height comes from the font rather than from the text field, which measures nothing until it has been
// given something to say and would leave the label a different height with every podcast.
- (NSSize)intrinsicContentSize {
    let font = (self.font ?: [NSFont systemFontOfSize:NSFont.systemFontSize]);
    let lineHeight = [NSLayoutManager.new defaultLineHeightForFont:font];

    return NSMakeSize(NSViewNoIntrinsicMetric, ceil(lineHeight));
}

// MARK: - Custom Accessors

- (NSString *)stringValue {
    return self.textField.stringValue;
}

- (void)setStringValue:(NSString *)stringValue {
    [self setStringValue:stringValue animated:NO];
}

- (void)setStringValue:(NSString *)stringValue animated:(BOOL)animated {
    if ([stringValue isEqualToString:self.textField.stringValue]) {
        return;
    }

    // Back to the beginning, because what stands there is a different name and finishing the journey of
    // the last one would start this one half way along.
    self.travelBegan = 0.0;

    if (!animated) {
        self.textField.stringValue = stringValue;
        [self.textField sizeToFit];
        [self placeTextAtOffset:0.0];
        [self startOrStopTravelling];

        return;
    }

    @weakify(self);
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kCrossfadeDuration;

        @strongify(self);
        self.textField.animator.alphaValue = 0.0;

    } completionHandler:^{
        @strongify(self);
        self.textField.stringValue = stringValue;
        [self.textField sizeToFit];
        [self placeTextAtOffset:0.0];
        [self startOrStopTravelling];

        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = kCrossfadeDuration;
            self.textField.animator.alphaValue = 1.0;

        } completionHandler:nil];
    }];
}

- (NSFont *)font {
    return self.textField.font;
}

- (void)setFont:(NSFont *)font {
    self.textField.font = font;
    [self.textField sizeToFit];
    [self invalidateIntrinsicContentSize];
    [self startOrStopTravelling];
}

- (NSColor *)textColor {
    return self.textField.textColor;
}

- (void)setTextColor:(NSColor *)textColor {
    self.textField.textColor = textColor;
}

// MARK: - Travelling

// How far the text reaches past the room it has. Nought where it fits, which is what says it stands
// still.
- (CGFloat)overflow {
    return MAX(NSWidth(self.textField.frame) - NSWidth(self.bounds), 0.0);
}

- (void)startOrStopTravelling {
    let wanted = (self.overflow > 0.0 && self.window != nil);

    if (!wanted) {
        [self stopTravelling];
        [self placeTextAtOffset:0.0];

        return;
    }

    if (_displayLink) {
        return;
    }

    _displayLink = [self displayLinkWithTarget:self selector:@selector(handleDisplayLink:)];
    [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}

- (void)stopTravelling {
    [_displayLink invalidate];
    _displayLink = nil;
    self.travelBegan = 0.0;
}

- (void)handleDisplayLink:(CADisplayLink *)displayLink {
    if (self.travelBegan == 0.0) {
        self.travelBegan = displayLink.timestamp;
    }

    [self placeTextAtOffset:[self offsetAtElapsed:displayLink.timestamp - self.travelBegan]];
}

- (CGFloat)currentOffset {
    return NSMinX(self.textField.frame);
}

- (void)placeTextAtOffset:(CGFloat)offset {
    var frame = self.textField.frame;
    frame.origin.x = offset;
    frame.origin.y = NSMidY(self.bounds) - (NSHeight(frame) / 2);
    self.textField.frame = frame;
}

/**
 Where the text stands at this moment of its journey.

 Worked out from the time elapsed rather than stepped, so a frame that arrives late lands where it
 belongs instead of leaving the text behind by however long it was.

 @param elapsed Seconds since the journey began.
 @return How far left the text is drawn, which is nought at the start and minus the overflow at the far
         end.
 */
- (CGFloat)offsetAtElapsed:(NSTimeInterval)elapsed {
    let overflow = self.overflow;
    if (overflow <= 0.0) {
        return 0.0;
    }

    let travelDuration = overflow / kTravelSpeed;
    let cycle = (2 * kEndPause) + (2 * travelDuration);
    let phase = fmod(elapsed, cycle);

    if (phase < kEndPause) {
        return 0.0;
    }

    if (phase < kEndPause + travelDuration) {
        return -overflow * ((phase - kEndPause) / travelDuration);
    }

    if (phase < (2 * kEndPause) + travelDuration) {
        return -overflow;
    }

    return -overflow * (1.0 - ((phase - (2 * kEndPause) - travelDuration) / travelDuration));
}

@end
