//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>

#import "LWStatusMenuCard.h"

#import "NSFont+Playable.h"
#import "NSTextField+Tools.h"

// Stated as macros, because the rounding of what sits inside a card is worked out from two of them and
// a constant cannot be built from another constant in C.
#define kCardCornerRadius 21.0
#define kCardPadding      12.0

// The card holding the podcasts keeps less, because what it holds is a list of rows that carry room of
// their own, where a card holding one thing has only its own padding to stand it off the edge.
#define kListCardPadding 8.0

const CGFloat kLWStatusMenuSpacing           = 6.0;
const CGFloat kLWStatusMenuPanelInset        = 16.0;
const CGFloat kLWStatusMenuWidth             = 300.0;
const CGFloat kLWStatusMenuCardCornerRadius  = kCardCornerRadius;
const CGFloat kLWStatusMenuCardPadding       = kCardPadding;
const CGFloat kLWStatusMenuListCardPadding   = kListCardPadding;
const CGFloat kLWStatusMenuInnerCornerRadius = kCardCornerRadius - kListCardPadding;

// How much a card grows under the pointer, and how long it takes to get there. Enough to see, far too
// little to move anything around it.
static const CGFloat kHoverScale = 1.04;
static const NSTimeInterval kHoverDuration = 0.15;

// What a card along the foot does under the pointer, taken from beam: a veil of white laid over the
// material, a faint white shadow that lifts it off what is behind, and the name and symbol in white
// rather than held back. The accent colour belongs to a row being chosen in a list, which is what a
// podcast in the card above is and what one of these is not.
static const CGFloat kHoverVeilAlpha = 0.04;
static const CGFloat kHoverShadowOpacity = 0.08;
static const CGFloat kHoverShadowRadius = 4.0;
static const CGFloat kHoverShadowOffset = 1.0;

// What the growing and shrinking is held under, so a card caught half way is taken up from where it is.
static NSString *const kHoverAnimationKey = @"LWStatusMenuCardHover";

// How large the symbol on an action card is drawn, and what it keeps between itself and the name.
static const CGFloat kActionSymbolPointSize = 20.0;
static const CGFloat kActionSymbolSpacing = 4.0;

/**
 How tall the symbol and the name stand in an action card.

 Both are the heights SwiftUI gives them, measured by building beam's own card in an NSHostingView: a
 symbol at 20 points comes out 25 tall and a name at the menu size less two comes out 15, which makes
 the card 68 against the 92 it is wide.

 AppKit is not the same. A symbol image asked for at 20 points measures 21 to 24 depending on which
 symbol it is, and the app's own typeface is a point shorter than the system's at the same size, so the
 cards came out between 63 and 66 tall and the three of them differed from one another. Stating both
 heights is what makes every card the size beam's is.
 */
static const CGFloat kActionSymbolBoxHeight = 25.0;
static const CGFloat kActionTitleBoxHeight = 15.0;

// What an action card keeps above and below the pair it holds. Nothing at the sides: the name spans the
// card and is centred in it, which is what leaves three of them room in the width of the panel.
static const CGFloat kActionVerticalPadding = 12.0;
static const CGFloat kActionHorizontalPadding = 0.0;

CGFloat LWStatusMenuFontSize(void) {
    return [NSFont menuFontOfSize:0.0].pointSize;
}

CGFloat LWStatusMenuSecondaryFontSize(void) {
    return LWStatusMenuFontSize() - 2.0;
}


// MARK: - LWStatusMenuCard

@interface LWStatusMenuCard ()
@property (nonatomic, strong) NSStackView *contentStack;
@property (nonatomic, strong) NSView *wash;

// What the card is drawn in, behind everything else it holds. Glass from macOS 26, and the material a
// popover carries before that. Kept as the plain type both share, because nothing here asks it
// anything afterwards except to be the right size.
@property (nonatomic, strong) NSView *backdrop;
@property (nonatomic, strong) NSLayoutConstraint *topInsetConstraint;
@property (nonatomic, strong) NSLayoutConstraint *bottomInsetConstraint;
@property (nonatomic, strong) NSLayoutConstraint *leadingInsetConstraint;
@property (nonatomic, strong) NSLayoutConstraint *trailingInsetConstraint;
@end

@implementation LWStatusMenuCard

+ (instancetype)card {
    let card = [[self alloc] initWithFrame:NSZeroRect];
    card.translatesAutoresizingMaskIntoConstraints = NO;

    [card setupBackdrop];
    [card setupWash];
    [card setupContentStack];

    return card;
}

// Whatever the running system draws a floating thing in, pinned behind everything else the card holds.
- (void)setupBackdrop {
    let backdrop = [self.class makeBackdrop];
    backdrop.translatesAutoresizingMaskIntoConstraints = NO;
    self.backdrop = backdrop;
    [self addSubview:backdrop];

    [NSLayoutConstraint activateConstraints:@[
        [backdrop.topAnchor constraintEqualToAnchor:self.topAnchor],
        [backdrop.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [backdrop.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [backdrop.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
    ]];
}

+ (NSView *)makeBackdrop {
    // Glass is what the system draws its own floating things in from macOS 26, and it rounds itself, so
    // nothing here shapes it.
    if (@available(macOS 26.0, *)) {
        let glass = NSGlassEffectView.new;
        glass.cornerRadius = kLWStatusMenuCardCornerRadius;
        glass.style = NSGlassEffectViewStyleRegular;

        return glass;
    }


    // Before that, the material a popover carries, which is what this is: something hanging off the menu
    // bar over whatever happens to be behind it. Blended behind the window, because the window itself is
    // transparent and the card is the only thing carrying material.
    let effect = NSVisualEffectView.new;
    effect.material = NSVisualEffectMaterialPopover;
    effect.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    effect.state = NSVisualEffectStateActive;

    // Shaped by a mask rather than by rounding its layer. A visual effect view draws its backdrop into
    // layers of its own and takes the shape from this image; rounding the layer by hand puts a corner on
    // what it composites into and leaves the backdrop flat, which is a grey rectangle rather than the
    // desktop showing through.
    effect.maskImage = [self roundedMaskOfRadius:kLWStatusMenuCardCornerRadius];

    return effect;
}

// A rounded rectangle one point wider and taller than its two corners, stretched from the middle. The
// caps have to name the whole of it, or a card of any other size would smear the corners along its
// edges.
+ (NSImage *)roundedMaskOfRadius:(CGFloat)radius {
    let edgeLength = (radius * 2) + 1;

    let mask = [NSImage imageWithSize:NSMakeSize(edgeLength, edgeLength) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [NSColor.blackColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];

        return YES;
    }];

    mask.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    mask.resizingMode = NSImageResizingModeStretch;

    return mask;
}

// Under what the card holds and over the material it carries, so a colour laid on here reads as the
// card being in that colour rather than as a sheet in front of it.
- (void)setupWash {
    let wash = NSView.new;
    wash.translatesAutoresizingMaskIntoConstraints = NO;
    wash.wantsLayer = YES;
    wash.layer.cornerRadius = kLWStatusMenuCardCornerRadius;
    wash.layer.masksToBounds = YES;
    self.wash = wash;
    [self addSubview:wash];

    [NSLayoutConstraint activateConstraints:@[
        [wash.topAnchor constraintEqualToAnchor:self.topAnchor],
        [wash.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [wash.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [wash.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
    ]];
}

- (void)setWashColor:(NSColor *)washColor {
    _washColor = washColor;

    // Glass takes a colour of its own and tints what shows through it, which is the thing a wash laid
    // over the top can only imitate. Where the card is glass, the wash stays clear and the glass does it.
    if (@available(macOS 26.0, *)) {
        if ([self.backdrop isKindOfClass:NSGlassEffectView.class]) {
            ((NSGlassEffectView *)self.backdrop).tintColor = washColor;
            self.wash.layer.backgroundColor = NSColor.clearColor.CGColor;

            return;
        }
    }

    self.wash.layer.backgroundColor = (washColor ?: NSColor.clearColor).CGColor;
}

- (void)setupContentStack {
    let contentStack = NSStackView.new;
    contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    contentStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    contentStack.alignment = NSLayoutAttributeLeading;
    contentStack.spacing = kLWStatusMenuSpacing;
    self.contentStack = contentStack;
    [self addSubview:contentStack];

    self.topInsetConstraint      = [contentStack.topAnchor constraintEqualToAnchor:self.topAnchor constant:kLWStatusMenuCardPadding];
    self.bottomInsetConstraint   = [self.bottomAnchor constraintEqualToAnchor:contentStack.bottomAnchor constant:kLWStatusMenuCardPadding];
    self.leadingInsetConstraint  = [contentStack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:kLWStatusMenuCardPadding];
    self.trailingInsetConstraint = [self.trailingAnchor constraintEqualToAnchor:contentStack.trailingAnchor constant:kLWStatusMenuCardPadding];

    [NSLayoutConstraint activateConstraints:@[
        self.topInsetConstraint,
        self.bottomInsetConstraint,
        self.leadingInsetConstraint,
        self.trailingInsetConstraint,
    ]];

    _contentInsets = NSEdgeInsetsMake(kLWStatusMenuCardPadding, kLWStatusMenuCardPadding,
                                      kLWStatusMenuCardPadding, kLWStatusMenuCardPadding);
}

- (void)addContentView:(NSView *)view height:(CGFloat)height {
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.contentStack addArrangedSubview:view];

    [view.widthAnchor constraintEqualToAnchor:self.contentStack.widthAnchor].active = YES;

    if (height > 0.0) {
        [view.heightAnchor constraintEqualToConstant:height].active = YES;
    }
}

// MARK: - Custom Accessors

- (void)setContentInsets:(NSEdgeInsets)contentInsets {
    _contentInsets = contentInsets;

    self.topInsetConstraint.constant      = contentInsets.top;
    self.bottomInsetConstraint.constant   = contentInsets.bottom;
    self.leadingInsetConstraint.constant  = contentInsets.left;
    self.trailingInsetConstraint.constant = contentInsets.right;
}

@end


// MARK: - LWStatusMenuActionCard

@interface LWStatusMenuActionCard ()
@property (nonatomic, strong) NSImageView *symbolView;
@property (nonatomic, strong) NSTextField *titleLabel;
@property (nonatomic, strong) NSView *hoverVeil;
@property (nonatomic, assign, getter=isHighlighted) BOOL highlighted;
@end

@implementation LWStatusMenuActionCard

+ (instancetype)cardWithSymbolNamed:(NSString *)symbolName title:(NSString *)title {
    LWStatusMenuActionCard *card = [super card];
    [card setupWithSymbolNamed:symbolName title:title];

    return card;
}

- (void)setupWithSymbolNamed:(NSString *)symbolName title:(NSString *)title {
    self.contentStack.spacing = kActionSymbolSpacing;
    self.contentInsets = NSEdgeInsetsMake(kActionVerticalPadding, kActionHorizontalPadding,
                                          kActionVerticalPadding, kActionHorizontalPadding);

    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:title];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", symbolName);
    }

    let symbolView = NSImageView.new;
    symbolView.translatesAutoresizingMaskIntoConstraints = NO;
    symbolView.image = [symbol imageWithSymbolConfiguration:
                        [NSImageSymbolConfiguration configurationWithPointSize:kActionSymbolPointSize
                                                                        weight:NSFontWeightRegular]] ?: symbol;
    symbolView.image.template = YES;
    symbolView.contentTintColor = NSColor.secondaryLabelColor;

    // Drawn at the size it was asked for and left in the middle of its box, never fitted to it. The box
    // is the same for all three cards whilst the symbols in them are not, which is what holds the cards
    // to one height.
    symbolView.imageScaling = NSImageScaleNone;
    symbolView.imageAlignment = NSImageAlignCenter;
    self.symbolView = symbolView;

    let titleLabel = LWPlainLabel.playableLabel;
    titleLabel.font = [NSFont fontWithName:NSFont.playableRegularFontName size:LWStatusMenuSecondaryFontSize()];
    titleLabel.textColor = NSColor.secondaryLabelColor;
    titleLabel.alignment = NSTextAlignmentCenter;
    titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLabel.stringValue = title;
    self.titleLabel = titleLabel;

    [self addContentView:symbolView height:kActionSymbolBoxHeight];
    [self addContentView:titleLabel height:kActionTitleBoxHeight];

    // Over the material rather than in it, because a visual effect view mixes what is behind the window
    // and not what is drawn on top of it. Under the symbol and the name, which stay readable on it.
    let hoverVeil = NSView.new;
    hoverVeil.translatesAutoresizingMaskIntoConstraints = NO;
    hoverVeil.wantsLayer = YES;
    hoverVeil.layer.backgroundColor = [NSColor.whiteColor colorWithAlphaComponent:kHoverVeilAlpha].CGColor;
    hoverVeil.layer.cornerRadius = kLWStatusMenuCardCornerRadius;
    hoverVeil.layer.masksToBounds = YES;
    hoverVeil.alphaValue = 0.0;
    self.hoverVeil = hoverVeil;
    [self addSubview:hoverVeil positioned:NSWindowBelow relativeTo:self.contentStack];

    [NSLayoutConstraint activateConstraints:@[
        [hoverVeil.topAnchor constraintEqualToAnchor:self.topAnchor],
        [hoverVeil.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [hoverVeil.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [hoverVeil.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
    ]];
}

// MARK: - NSView

- (void)updateTrackingAreas {
    [super updateTrackingAreas];

    for (NSTrackingArea *theArea in self.trackingAreas) {
        [self removeTrackingArea:theArea];
    }

    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                      options:(NSTrackingActiveAlways | NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect)
                                                        owner:self
                                                     userInfo:nil]];
}

// The panel never takes the keyboard and never brings Playable to the front, so the first click on it is
// the click that has to act. Left alone, AppKit would spend it on making the window current.
- (BOOL)acceptsFirstMouse:(NSEvent *)event {
    return YES;
}

// Claimed here so the release that follows arrives at this card. A view that lets the press pass sees
// no release either.
- (void)mouseDown:(NSEvent *)event {
}

- (void)mouseEntered:(NSEvent *)event {
    self.highlighted = YES;
}

- (void)mouseExited:(NSEvent *)event {
    self.highlighted = NO;
}

- (void)mouseUp:(NSEvent *)event {
    if (self.actionHandler) {
        self.actionHandler();
    }
}

// MARK: - Custom Accessors

- (void)setHighlighted:(BOOL)highlighted {
    if (_highlighted == highlighted) {
        return;
    }

    _highlighted = highlighted;

    let mark = (highlighted ? NSColor.whiteColor : NSColor.secondaryLabelColor);
    self.symbolView.contentTintColor = mark;
    self.titleLabel.textColor = mark;

    // Above the card rather than under it, which is what makes it read as lifted towards whoever is
    // pointing at it rather than as standing on a surface.
    self.layer.shadowColor = NSColor.whiteColor.CGColor;
    self.layer.shadowOpacity = (highlighted ? kHoverShadowOpacity : 0.0);
    self.layer.shadowRadius = kHoverShadowRadius;
    self.layer.shadowOffset = CGSizeMake(0.0, kHoverShadowOffset);

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kHoverDuration;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

        self.hoverVeil.animator.alphaValue = (highlighted ? 1.0 : 0.0);

    } completionHandler:nil];

    // The size is moved on the layer rather than through the animator, which animates what a view lays
    // out and not what its layer is transformed by. Neither end of the travel is named, so Core
    // Animation takes it up from wherever the card has got to, which is what makes a pointer passing
    // quickly over it look right.
    let travel = [CABasicAnimation animationWithKeyPath:@"transform"];
    travel.duration = kHoverDuration;
    travel.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

    self.layer.transform = LWScaleAboutCentre(self.bounds.size, (highlighted ? kHoverScale : 1.0));
    [self.layer addAnimation:travel forKey:kHoverAnimationKey];
}

@end
