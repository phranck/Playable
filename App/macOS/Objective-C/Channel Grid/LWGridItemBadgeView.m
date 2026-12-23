//
//  Created by Frank Gregor on 19.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWGridItemBadgeView.h"
#import "NSColor+Playable.h"
#import "NSFont+Playable.h"

static NSString *const kBadgeScaleAnimationKey     = @"LWGridItemBadgeScale";
static NSString *const kBadgeCrossoverAnimationKey = @"LWGridItemBadgeCrossover";

// Long enough to be seen as one word becoming another, short enough that a podcast changing state does
// not hold the eye whilst the rest of the grid carries on.
static const NSTimeInterval kCrossoverDuration = 0.25;

// The light appearance keeps the rim related to its fill while separating the two visibly.
static const CGFloat kLightAppearanceRimWhiteFraction = 0.40;

@interface LWGridItemBadgeView ()
@property (nonatomic, assign) BOOL wantsToBeVisible;

/// The coloured area inside the ring, carrying the rim. Every badge has exactly one.
@property (nonatomic, strong) NSView *shape;

/// What it is filled with, kept as a colour because a layer holds a CGColor and cannot follow an
/// appearance change on its own.
@property (nonatomic, strong) NSColor *color;

/// The badge's own width, which is the one measurement that moves: a capsule is as wide as its word.
@property (nonatomic, strong) NSLayoutConstraint *widthConstraint;

// What the badge holds. Exactly one of these is ever set.
@property (nonatomic, strong, nullable) NSImage *symbol;
@property (nonatomic, copy, nullable) NSString *text;

// The view that draws it, made by -render the first time it is needed.
@property (nonatomic, strong, nullable) NSImageView *symbolView;
@property (nonatomic, strong, nullable) NSTextField *label;
@end

@implementation LWGridItemBadgeView

// MARK: - What every badge is

/**
 The badge itself: a ring of window backdrop, a coloured shape inside it, and an appearance-aware rim.

 The only place any of it is made. Nothing here knows whether the badge will hold a symbol or a word;
 a circle and a capsule differ by the width they are given and by nothing else.
 */
- (instancetype)initWithShapeOfSize:(NSSize)shapeSize color:(NSColor *)color {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.blendingMode = NSVisualEffectBlendingModeBehindWindow;

    // Held back with the window rather than always at full strength. The surface the covers lie on does
    // the same, and measured against the gap between two covers this ring is (74,74,74) beside (74,74,74)
    // whilst the window is in front and (44,44,44) beside (44,44,44) once it is not. Forced active it
    // stayed at 74 whilst everything around it went to 44, and the ring stood out on its own.
    self.state = NSVisualEffectStateFollowsWindowActiveState;

    let size = NSMakeSize(shapeSize.width + (2 * kLWGridItemBadgeRingWidth),
                          shapeSize.height + (2 * kLWGridItemBadgeRingWidth));
    self.maskImage = [self maskOfSize:size rounding:size.height / 2];

    self.widthConstraint = [self.widthAnchor constraintEqualToConstant:size.width];
    self.widthConstraint.active = YES;
    [self.heightAnchor constraintEqualToConstant:size.height].active = YES;

    // A view of its own rather than a background on the effect view, because the effect view is the
    // backdrop ring: colouring it would fill the hole that ring cuts instead of sitting inside it.
    let shape = NSView.new;
    shape.translatesAutoresizingMaskIntoConstraints = NO;
    shape.wantsLayer = YES;
    shape.layer.cornerRadius = shapeSize.height / 2;
    shape.layer.borderWidth = kLWGridItemBadgeOutlineWidth;
    [self addSubview:shape];

    self.shape = shape;
    self.color = color;
    [self updateColors];

    // Pinned to the badge's edges rather than given a size of its own, so the one constraint that moves
    // when a word changes is the badge's width and the shape follows it.
    [NSLayoutConstraint activateConstraints:@[
        [shape.leftAnchor constraintEqualToAnchor:self.leftAnchor constant:kLWGridItemBadgeRingWidth],
        [shape.rightAnchor constraintEqualToAnchor:self.rightAnchor constant:-kLWGridItemBadgeRingWidth],
        [shape.topAnchor constraintEqualToAnchor:self.topAnchor constant:kLWGridItemBadgeRingWidth],
        [shape.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-kLWGridItemBadgeRingWidth]
    ]];

    return self;
}

// A visual effect view takes its shape from a mask image, and the image is stretched from its middle,
// so the caps have to name everything the rounding touches or a resize would smear the corners flat.
// Naming exactly the rounding and no more is what lets one mask serve a capsule at any width. On a
// circle the rounding is half of either side anyway, so nothing is left to stretch.
- (NSImage *)maskOfSize:(NSSize)size rounding:(CGFloat)rounding {
    let mask = [NSImage imageWithSize:size
                              flipped:NO
                       drawingHandler:^BOOL(NSRect rect) {
                           [NSColor.blackColor setFill];
                           [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:rounding yRadius:rounding] fill];

                           return YES;
                       }];

    mask.capInsets = NSEdgeInsetsMake(rounding, rounding, rounding, rounding);
    mask.resizingMode = NSImageResizingModeStretch;

    return mask;
}

// MARK: - The two of them

/// Every badge stands this tall, so the ends of a capsule are the circle of a symbol badge exactly.
+ (CGFloat)shapeHeight {
    return kLWBadgeShapeHeight;
}

/// How wide the shape has to be for a word, which is the word plus what stands either side of it.
+ (CGFloat)shapeWidthForText:(NSString *)text {
    let label = [self labelWithText:text];

    return ceil(label.intrinsicContentSize.width) + (2 * kLWStateBadgePaddingHorizontal);
}

- (instancetype)initWithSymbol:(NSImage *)symbol color:(NSColor *)color {
    self = [self initWithShapeOfSize:NSMakeSize(self.class.shapeHeight, self.class.shapeHeight) color:color];
    if (!self) return nil;

    self.symbol = symbol;
    [self render];

    return self;
}

- (instancetype)initWithText:(NSString *)text color:(NSColor *)color {
    self = [self initWithShapeOfSize:NSMakeSize([self.class shapeWidthForText:text], self.class.shapeHeight)
                               color:color];
    if (!self) return nil;

    self.text = text;
    [self render];

    return self;
}

/**
 Draws what the badge holds onto the shape: a symbol, or a word, and never both.

 The one place in the class that asks which it is. Everything around it was built without knowing.
 */
- (void)render {
    if (self.symbol) {
        if (!self.symbolView) {
            let symbolView = NSImageView.new;
            symbolView.translatesAutoresizingMaskIntoConstraints = NO;

            // White on the colour, as a word is, so the symbol handed in needs no colours of its own
            // and no rim around it: the badge carries both.
            symbolView.contentTintColor = NSColor.whiteColor;
            self.symbolView = symbolView;

            [self.shape addSubview:symbolView];
            [self centreOnShape:symbolView raisedBy:0.0];
        }

        self.symbolView.image = self.symbol;

        return;
    }

    if (!self.label) {
        self.label = [self.class labelWithText:(self.text ?: @"")];

        [self.shape addSubview:self.label];
        // The baseline anchors the actual capitals independently of the text field's line-box padding.
        // Using one cap height keeps every state on the same line, including rounded letters.
        [NSLayoutConstraint activateConstraints:@[
            [self.label.centerXAnchor constraintEqualToAnchor:self.shape.centerXAnchor],
            [self.label.firstBaselineAnchor constraintEqualToAnchor:self.shape.centerYAnchor
                                                           constant:self.label.font.capHeight / 2.0]
        ]];
    }

    self.label.stringValue = (self.text ?: @"");
}

- (void)centreOnShape:(NSView *)view raisedBy:(CGFloat)offset {
    [NSLayoutConstraint activateConstraints:@[
        [view.centerXAnchor constraintEqualToAnchor:self.shape.centerXAnchor],
        [view.centerYAnchor constraintEqualToAnchor:self.shape.centerYAnchor constant:offset]
    ]];
}

+ (NSTextField *)labelWithText:(NSString *)text {
    let label = [NSTextField labelWithString:text];
    label.translatesAutoresizingMaskIntoConstraints = NO;
    label.font = [NSFont fontWithName:NSFont.playableBoldFontName size:kLWStateBadgeFontSize];
    label.textColor = NSColor.whiteColor;
    label.alignment = NSTextAlignmentCenter;

    return label;
}

// MARK: - Changing what it says

- (void)setText:(NSString *)text color:(NSColor *)color crossover:(BOOL)crossover {
    if (self.symbol || ([self.text isEqualToString:text] && [self.color isEqual:color])) {
        return;
    }

    // The word and the colour fade into the new ones rather than being swapped in a single frame, which
    // on a grid of covers reads as a flicker. Both layers carry the transition: the shape for the
    // colour, the label for the word.
    if (crossover) {
        let fade = CATransition.animation;
        fade.type = kCATransitionFade;
        fade.duration = kCrossoverDuration;

        [self.shape.layer addAnimation:fade forKey:kBadgeCrossoverAnimationKey];
        [self.label.layer addAnimation:fade forKey:kBadgeCrossoverAnimationKey];
    }

    self.text = text;
    self.color = color;
    [self updateColors];
    [self render];

    // The capsule is as wide as its word, so a longer one widens it. It travels with the fade rather
    // than jumping ahead of it.
    let width = [self.class shapeWidthForText:text] + (2 * kLWGridItemBadgeRingWidth);
    if (width == self.widthConstraint.constant) {
        return;
    }

    if (!crossover) {
        self.widthConstraint.constant = width;

        return;
    }

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kCrossoverDuration;
        context.allowsImplicitAnimation = YES;
        self.widthConstraint.animator.constant = width;
        [self.superview layoutSubtreeIfNeeded];
    }];
}

// Layers keep resolved colours, so both the fill and its rim must follow state and appearance changes.
- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];

    [self updateColors];
}

- (void)updateColors {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        let fill = [self.color colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
        let appearance = [self.effectiveAppearance
            bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
        let rim = ([appearance isEqualToString:NSAppearanceNameDarkAqua]
                       ? NSColor.whiteColor
                       : [fill blendedColorWithFraction:kLightAppearanceRimWhiteFraction ofColor:NSColor.whiteColor]);

        self.shape.layer.backgroundColor = fill.CGColor;
        self.shape.layer.borderColor = rim.CGColor;
    }];
}

// MARK: - Coming and going

- (void)setVisible:(BOOL)visible animated:(BOOL)animated {
    // Every item hears that something changed, and for all but one of them nothing has. Without this
    // they would all plop at once.
    let alreadyThere = (visible == self.wantsToBeVisible
                        && visible == !self.isHidden
                        && [self.layer animationForKey:kBadgeScaleAnimationKey] == nil);

    self.wantsToBeVisible = visible;

    if (alreadyThere) {
        return;
    }

    [self.layer removeAnimationForKey:kBadgeScaleAnimationKey];

    if (!animated) {
        self.layer.transform = CATransform3DIdentity;
        self.hidden = !visible;

        return;
    }

    self.hidden = NO;

    let travel = LWPopAnimation(self.bounds.size, visible);

    @weakify(self);
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        @strongify(self);

        // What it was asked for last is what it ends up as. An animation interrupted half way by a row
        // being recycled would otherwise leave a mark on the wrong podcast.
        [self.layer removeAnimationForKey:kBadgeScaleAnimationKey];
        self.layer.transform = CATransform3DIdentity;
        self.hidden = !self.wantsToBeVisible;
    }];
    [self.layer addAnimation:travel forKey:kBadgeScaleAnimationKey];
    [CATransaction commit];
}

- (NSView *)hitTest:(NSPoint)point {
    return nil;
}

@end


@implementation LWGridItemBadgeView (ChannelState)

+ (instancetype)stateBadge {
    // Built with a word so the capsule has a shape from the start. Which word does not matter: the
    // badge is hidden until it is given a state, and it takes its width from whatever it is then told.
    let badge = [[self alloc] initWithText:[self nameForChannelState:LWChannelStateLive]
                                     color:[self colorForChannelState:LWChannelStateLive]];
    badge.hidden = YES;

    return badge;
}

- (void)showChannelState:(LWChannelState)state animated:(BOOL)animated {
    let color = [LWGridItemBadgeView colorForChannelState:state];
    let name = [LWGridItemBadgeView nameForChannelState:state];

    if (!color || !name) {
        [self setVisible:NO animated:animated];

        return;
    }

    // A badge already on screen fades from one word to the next. One that is arriving grows out of its
    // own middle with the new word already on it, and doing both at once would fight.
    let crossover = (animated && self.wantsToBeVisible && !self.isHidden);

    [self setText:name color:color crossover:crossover];
    [self setVisible:YES animated:animated];
}

// The colours a control room signals with, as far as a cover has room for them. Neither switch below
// carries a default, so a state added to the enum stops the build here rather than turning up on
// screen unnamed and uncoloured.
//
// Blue is deliberately absent: NSColor.subscriptionColor is Playable's own blue and already means
// "followed" on the mark standing beside these.
+ (NSColor *)colorForChannelState:(LWChannelState)state {
    let signal = [self signalColorForChannelState:state];

    // Every one of them is taken down until the word on it can be read. At full strength not one is
    // dark enough: the system yellow carries a contrast ratio of 1.51 against white, where 4.5 is what
    // normal text wants.
    return signal.readableUnderWhiteText;
}

+ (NSColor *)signalColorForChannelState:(LWChannelState)state {
    switch (state) {
        // The standby lamp: the microphone is about to open.
        case LWChannelStatePreshow:  return NSColor.systemYellowColor;

        // The ON AIR lamp, which is red wherever there is one.
        case LWChannelStateLive:     return NSColor.systemRedColor;

        // On air and paused, which sits between standby and on air.
        case LWChannelStateBreak:    return NSColor.systemOrangeColor;

        // The show has ended whilst the stream is still up. Cool rather than hot, so it is plainly not
        // one of the two states around a live show.
        case LWChannelStatePostShow: return NSColor.systemTealColor;

        // Reachable, nothing being broadcast. The studio-free lamp.
        case LWChannelStateOnline:   return NSColor.systemGreenColor;

        // A test transmission, and plainly not a programme. The colour bars of a test card, and the one
        // colour a broadcast never wears by accident.
        case LWChannelStateTest:     return NSColor.systemPurpleColor;

        // The absence of a state rather than one of them.
        case LWChannelStateOffline:
        case LWChannelStateUndefined: return nil;
    }
}

// Set in capitals, as a lamp in a control room is lettered. One place rather than six, so a word
// added later is set the same way without anybody remembering to do it.
//
// The words keep their English spelling in German too. Preshow, Postshow and Live are what the
// Ultraschall and StudioLink community say in German sentences, and translating two of the six whilst
// leaving four would read worse than translating none. They go through the catalogues all the same, so
// giving them German words later moves no code.
+ (NSString *)nameForChannelState:(LWChannelState)state {
    return [self plainNameForChannelState:state].localizedUppercaseString;
}

+ (NSString *)plainNameForChannelState:(LWChannelState)state {
    switch (state) {
        case LWChannelStatePreshow:  return NSLocalizedString(@"Preshow", @"Grid item state badge");
        case LWChannelStateLive:     return NSLocalizedString(@"Live", @"Grid item state badge");
        case LWChannelStateBreak:    return NSLocalizedString(@"Break", @"Grid item state badge");
        case LWChannelStatePostShow: return NSLocalizedString(@"Postshow", @"Grid item state badge");
        case LWChannelStateOnline:   return NSLocalizedString(@"Online", @"Grid item state badge");
        case LWChannelStateTest:     return NSLocalizedString(@"Test", @"Grid item state badge");

        case LWChannelStateOffline:
        case LWChannelStateUndefined: return nil;
    }
}

@end
