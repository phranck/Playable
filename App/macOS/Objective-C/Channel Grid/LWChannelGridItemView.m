//
//  Created by Frank Gregor on 27/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWApplicationDelegate.h"
#import "LWApplicationViewController.h"
#import "LWChannelGridItemView.h"
#import "LWChannelGridItemControlView.h"
#import "LWChannel.h"
#import "LWGridItemBadgeView.h"
#import "NSColor+Playable.h"

#import "LWPlayer.h"
#import "LWPlayerView.h"
#import "LWPlayerViewController.h"
#import "LWPlayerPlayPauseButton.h"

#import "NSFont+Playable.h"
#import "NSImage+Playable.h"
#import "NSImageView+Playable.h"
#import "NSTextField+Tools.h"
#import "NSView+Playable.h"


static const CGFloat kLabelTopConstraintConstant = 2.0;

@interface LWChannelGridItemView ()
@property (nonatomic, strong) NSView *imageContainer;
@property (nonatomic, strong) NSImageView *imageView;
@property (nonatomic, strong) LWGridItemBadgeView *subscriptionBadge;
@property (nonatomic, strong) LWGridItemBadgeView *stateBadge;

/// Exactly one of these is active: the state stands on the corner until the followed mark takes it.
@property (nonatomic, strong) NSLayoutConstraint *stateBadgeOnCorner;
@property (nonatomic, strong) NSLayoutConstraint *stateBadgeBesideMark;
@property (nonatomic, strong) NSTextField *textField;
@property (nonatomic, strong) NSTextField *channelStatusLabel;
@end

@implementation LWChannelGridItemView

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    self.wantsLayer = YES;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    // Keep the outer item unrounded: setting its backing layer's corner radius makes AppKit enable
    // clipsToBounds again, cutting off the badges. Only the artwork and its container are rounded.
    self.clipsToBounds = NO;

    [self setupUI];

    return self;
}

- (void)setupUI {
    // The container casts the shadow rather than the artwork, because the artwork clips itself to its
    // corner and a layer that clips cannot cast past its own edge.
    let imageContainer = NSView.new;
    imageContainer.translatesAutoresizingMaskIntoConstraints = NO;
    imageContainer.layer.cornerRadius = kLWCornerRadius;
    imageContainer.layer.masksToBounds = NO;
    imageContainer.backgroundColor = NSColor.clearColor;

    imageContainer.layer.shadowColor = NSColor.blackColor.CGColor;
    imageContainer.layer.shadowOpacity = kLWCoverShadowOpacity;
    imageContainer.layer.shadowRadius = kLWCoverShadowRadius;
    imageContainer.layer.shadowOffset = CGSizeMake(0.0, -kLWCoverShadowDrop);
    self.imageContainer = imageContainer;
    [self addSubview:self.imageContainer];


    self.imageView = NSImageView.playableRoundedImageView;
    [self.imageContainer addSubview:self.imageView];


    let textField = NSTextField.playableLabel;
    textField.maximumNumberOfLines = 2;
    textField.font = [NSFont fontWithName:NSFont.playableRegularFontName size:13.0];
    self.textField = textField;
    [self addSubview:self.textField];


    let channelStatusLabel = NSTextField.playableLabel;
    channelStatusLabel.textColor = [NSColor.controlTextColor colorWithAlphaComponent:0.42];
    channelStatusLabel.alignment = NSTextAlignmentCenter;
    channelStatusLabel.font = [NSFont fontWithName:NSFont.playableRegularFontName size:13.0];
    self.channelStatusLabel = channelStatusLabel;
    [self addSubview:self.channelStatusLabel];


    // Added last and beside the container rather than inside it, so it stays on top of the overlay that
    // appears whilst the pointer rests on the cover.
    // A plain glyph in one colour: the badge tints it white and draws the rim around it, so nothing is
    // baked into the image and it follows the appearance like everything else on the badge.
    let symbol = [NSImage paletteSymbolNamed:@"hand.thumbsup.fill"
                                   pointSize:kLWBadgeSymbolPointSize
                               paletteColors:@[ NSColor.whiteColor ]
                                 description:NSLocalizedString(@"Subscribed podcast", @"Grid item badge")];
    let subscriptionBadge = [[LWGridItemBadgeView alloc] initWithSymbol:symbol color:NSColor.subscriptionColor];
    subscriptionBadge.hidden = YES;
    self.subscriptionBadge = subscriptionBadge;
    [self addSubview:self.subscriptionBadge];

    let stateBadge = LWGridItemBadgeView.stateBadge;
    self.stateBadge = stateBadge;
    [self addSubview:self.stateBadge];

    // Held rather than built in -updateConstraints, because exactly one of them is active at a time and
    // that is decided later, by whether this podcast is followed.
    self.stateBadgeOnCorner = [self.stateBadge.rightAnchor constraintEqualToAnchor:self.imageView.rightAnchor
                                                                          constant:kLWGridItemBadgeOverhang];
    self.stateBadgeBesideMark = [self.stateBadge.rightAnchor constraintEqualToAnchor:self.subscriptionBadge.leftAnchor
                                                                            constant:-kLWGridItemBadgeGap];
    self.stateBadgeOnCorner.active = YES;
}

/**
 Moves the state out of the followed mark's way, or back onto the corner when the mark has gone.

 Two constraints rather than one with a changing constant, because the view it hangs from changes too:
 on the corner it answers to the cover, beside the mark it answers to the mark.
 */
- (void)placeStateBadgeBesideMark:(BOOL)besideMark animated:(BOOL)animated {
    if (self.stateBadgeBesideMark.isActive == besideMark) {
        return;
    }

    (besideMark ? self.stateBadgeOnCorner : self.stateBadgeBesideMark).active = NO;
    (besideMark ? self.stateBadgeBesideMark : self.stateBadgeOnCorner).active = YES;

    if (!animated) {
        [self layoutSubtreeIfNeeded];

        return;
    }

    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.allowsImplicitAnimation = YES;
        [self layoutSubtreeIfNeeded];
    }];
}

/** Shows or hides the subscription badge, growing it out of its middle where asked to animate. */
- (void)setSubscriptionBadgeVisible:(BOOL)visible animated:(BOOL)animated {
    [self.subscriptionBadge setVisible:visible animated:animated];
    [self placeStateBadgeBesideMark:visible animated:animated];
}

/** Says what state the podcast is in, or nothing at all where the state is not worth saying. */
- (void)setChannelState:(LWChannelState)state animated:(BOOL)animated {
    [self.stateBadge showChannelState:state animated:animated];
}

// The rounding is asked of the window rather than taken from a constant, because the window's own
// corner is what it follows and that differs between versions of macOS. A view has no window whilst it
// is being built, so this is the first moment it can be answered.
- (void)layout {
    [super layout];

    let cornerRadius = LWGridItemCornerRadius(self.window);

    self.imageContainer.layer.cornerRadius = cornerRadius;
    self.imageView.layer.cornerRadius = cornerRadius;

    // Named rather than left to be worked out from what the layer draws, because the container draws
    // nothing: it is a clear view holding the artwork, and a shadow taken from that is no shadow at
    // all. The path is the cover's own outline, so the shadow follows its corner.
    let coverOutline = CGPathCreateWithRoundedRect(self.imageContainer.bounds, cornerRadius, cornerRadius, NULL);
    self.imageContainer.layer.shadowPath = coverOutline;
    CGPathRelease(coverOutline);
}

// MARK: - Whilst another window is in front

// The whole item loses its colour, artwork and the mark on its corner alike, rather than the picture
// alone: a coloured badge over a grey cover is the one thing that would still be shouting.
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];

    [self desaturateWhilstWindowIsInactive];
}

// MARK: - Auto Layout

- (void)updateConstraints {
    var constraints = NSMutableArray.new;

    [constraints addObjectsFromArray:@[
        [self.imageView.centerXAnchor constraintEqualToAnchor:self.imageView.superview.centerXAnchor],
        [self.imageView.topAnchor constraintEqualToAnchor:self.imageView.superview.topAnchor],
        [self.imageView.widthAnchor constraintEqualToAnchor:self.imageView.superview.widthAnchor],
        [self.imageView.heightAnchor constraintEqualToAnchor:self.imageView.widthAnchor],

        [self.textField.topAnchor constraintEqualToAnchor:self.imageContainer.bottomAnchor constant:kLabelTopConstraintConstant],
        [self.textField.leftAnchor constraintEqualToAnchor:self.textField.superview.leftAnchor],
        [self.textField.rightAnchor constraintEqualToAnchor:self.textField.superview.rightAnchor],

        [self.channelStatusLabel.topAnchor constraintEqualToAnchor:self.textField.bottomAnchor],
        [self.channelStatusLabel.leftAnchor constraintEqualToAnchor:self.channelStatusLabel.superview.leftAnchor],
        [self.channelStatusLabel.rightAnchor constraintEqualToAnchor:self.channelStatusLabel.superview.rightAnchor],

        // The followed mark hangs over the two edges it sits on. The grid is clipped that much further
        // out than the covers reach, so the badge on the last column keeps its whole circle.
        [self.subscriptionBadge.rightAnchor constraintEqualToAnchor:self.imageView.rightAnchor
                                                           constant:kLWGridItemBadgeOverhang],
        [self.subscriptionBadge.topAnchor constraintEqualToAnchor:self.imageView.topAnchor
                                                         constant:-kLWGridItemBadgeOverhang],

        // The state stands on the same line. Which side of it is pinned depends on whether the followed
        // mark is there at all, which -placeStateBadgeBesideMark:animated: decides. Both are the same
        // height, so the ends of the capsule and the circle of the mark are the same shape.
        [self.stateBadge.topAnchor constraintEqualToAnchor:self.subscriptionBadge.topAnchor],

        [self.imageContainer.topAnchor constraintEqualToAnchor:self.imageContainer.superview.topAnchor],
        [self.imageContainer.centerXAnchor constraintEqualToAnchor:self.imageContainer.superview.centerXAnchor],
        [self.imageContainer.widthAnchor constraintEqualToAnchor:self.imageContainer.superview.widthAnchor],
        [self.imageContainer.heightAnchor constraintEqualToAnchor:self.imageContainer.widthAnchor],
    ]];

    if (self.controlView) {
        [constraints addObjectsFromArray:@[
            [self.controlView.topAnchor constraintEqualToAnchor:self.controlView.superview.topAnchor],
            [self.controlView.leftAnchor constraintEqualToAnchor:self.controlView.superview.leftAnchor],
            [self.controlView.rightAnchor constraintEqualToAnchor:self.controlView.superview.rightAnchor],
            [self.controlView.bottomAnchor constraintEqualToAnchor:self.controlView.superview.bottomAnchor],
        ]];
    }
    [NSLayoutConstraint activateConstraints:constraints];
    constraints = nil;

    [super updateConstraints];
}

@end
