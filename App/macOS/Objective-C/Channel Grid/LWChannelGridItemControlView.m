//
//  Created by Frank Gregor on 28/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelGridItemControlView.h"
#import "LWPlayerPlayPauseButton.h"
#import "LWChannel.h"
#import "LWShareLink.h"

#import "NSButton+Tools.h"
#import "NSColor+Playable.h"
#import "NSImage+Playable.h"
#import "PFUser+Playable.h"
#import "NSImage+Tools.h"
#import "NSView+Playable.h"

static const CGFloat kOverlayHeight = 55.0;

/**
 Whether a card offers sharing at all.

 Off whilst playable.at is not serving the addresses Playable would hand out. A button that produces a
 link nobody can open promises something that does not exist yet, and a link like that is worse in
 somebody else's hands than no button is in this one.

 Nothing else has to change with it. The button is not built, and the follow button was centred on
 the card rather than beside it, so the row closes up on its own.
 */
static const BOOL kGridItemOffersSharing = NO;

@interface LWChannelGridItemControlView () <NSSharingServicePickerDelegate>
@property (nonatomic, strong) LWPlayerPlayPauseButton *playPauseButton;
@property (nonatomic, strong) NSButton *subscribeButton;
@property (nonatomic, strong) NSButton *shareButton;
@property (nonatomic, readonly) NSRect bottomOverlay;

// Held for as long as the menu is open, because the picker is what carries the delegate that says
// when it closed, and nothing else keeps it alive once the method that showed it has returned.
@property (nonatomic, strong) NSSharingServicePicker *sharePicker;
@end

@implementation LWChannelGridItemControlView

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;

    [self setupUI];
    [self setupConstraints];
    [self setupNotifications];

    return self;
}

- (void)dealloc {
    // A control view is built on mouse enter and torn down on mouse exit, so every hover over the
    // grid would otherwise add another set of registrations that outlives the view.
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)setupUI {
    let playPauseButton = [LWPlayerPlayPauseButton buttonWithSize:NSMakeSize(52.0, 52.0) actionHandler:nil];
    playPauseButton.borderWidth = 1.0;
    playPauseButton.layer.cornerRadius = playPauseButton.bounds.size.width/2;
    playPauseButton.layer.backgroundColor = [NSColor colorWithCalibratedWhite:0 alpha:0.65].CGColor;
    _playPauseButton = playPauseButton;
    [self addSubview:_playPauseButton];


    // Both buttons measure the same, so the mark decides it once and neither is a point off the other.
    // Larger than the mark by the slack that keeps a small target comfortable.
    let buttonEdge = kLWOverlayButtonDiameter + kLWOverlayButtonHitSlack;
    let buttonSize = NSMakeSize(buttonEdge, buttonEdge);

    // The symbol goes on with the button rather than after it. NSButton rejects a nil image, and the
    // layout below sits the button by the height of what it shows.
    let subscribeButton = [NSButton buttonWithImage:self.subscribeSymbol actionHandler:nil];
    subscribeButton.translatesAutoresizingMaskIntoConstraints = NO;
    subscribeButton.toolTip    = self.subscribeActionDescription;
    subscribeButton.bordered   = NO;
    subscribeButton.frame = NSMakeRect(0, 0, buttonSize.width, buttonSize.height);
    self.subscribeButton = subscribeButton;
    [self addSubview:self.subscribeButton];


    if (kGridItemOffersSharing) {
        let shareButton = [NSButton buttonWithImage:self.shareSymbol actionHandler:^(NSButton *sender) {
            [self shareChannelFrom:sender];
        }];
        shareButton.translatesAutoresizingMaskIntoConstraints = NO;
        shareButton.toolTip  = self.shareActionDescription;
        shareButton.bordered = NO;
        shareButton.frame = NSMakeRect(0, 0, buttonSize.width, buttonSize.height);
        self.shareButton = shareButton;
        [self addSubview:self.shareButton];
    }
}

// MARK: - Sharing

- (NSString *)shareActionDescription {
    return NSLocalizedString(@"Share this podcast", @"Grid item overlay symbol");
}

// The symbol carries its own circle, so it is drawn as it comes rather than laid on a shape of ours.
// Hierarchical is what the player buttons use: one colour, with the symbol's own layers separating
// themselves by weight, which is what keeps the arrow legible on the disc.
- (NSImage *)shareSymbol {
    return [NSImage hierarchicalSymbolNamed:@"square.and.arrow.up.circle.fill"
                                  pointSize:kLWOverlayButtonDiameter
                                      color:NSColor.whiteColor
                                description:self.shareActionDescription];
}

- (BOOL)isShowingShareMenu {
    return self.sharePicker != nil;
}

// Everything the system offers for a link, which is Mail, Messages, AirDrop and copying it, rather
// than a menu of our own that would name fewer of them and age.
- (void)shareChannelFrom:(NSButton *)sender {
    let url = [LWShareLink urlForChannel:self.channel];
    if (!url) return;

    let picker = [[NSSharingServicePicker alloc] initWithItems:@[ url ]];
    picker.delegate = self;

    // Kept before the menu is shown rather than after, because showing it is what lets the pointer
    // leave the card, and whatever tears this view down on that has to find the menu already open.
    self.sharePicker = picker;

    [picker showRelativeToRect:sender.bounds ofView:sender preferredEdge:NSRectEdgeMinY];
}

// MARK: - NSSharingServicePickerDelegate

// Called with a service when something was chosen and with nil when the menu was dismissed, so this
// is the one place that knows the menu is gone either way.
- (void)sharingServicePicker:(NSSharingServicePicker *)picker didChooseSharingService:(NSSharingService *)service {
    self.sharePicker = nil;

    if (self.shareMenuDidCloseHandler) {
        self.shareMenuDidCloseHandler();
    }
}

- (void)setupNotifications {
    let nc = NSNotificationCenter.defaultCenter;

    [nc addObserver:self selector:@selector(performPlayPauseButtonOnState:)             name:LWPlayerDidStartPlayingNotification       object:nil];
    [nc addObserver:self selector:@selector(performPlayPauseButtonOnState:)             name:LWPlayerDidResumePlayingNotification      object:nil];
    [nc addObserver:self selector:@selector(performPlayPauseButtonOffState:)            name:LWPlayerDidPausePlayingNotification       object:nil];
    [nc addObserver:self selector:@selector(performPlayPauseButtonOffState:)            name:LWPlayerDidStopPlayingNotification        object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidChangedChannelNotification:) name:LWPlayerDidChangedChannelNotification     object:nil];
    [nc addObserver:self selector:@selector(handleChannelSubscriptionUpdatedNotification:) name:LWChannelSubscriptionUpdatedNotification object:nil];
}

- (void)setupConstraints {
    [NSLayoutConstraint activateConstraints:@[
        [self.playPauseButton.centerXAnchor constraintEqualToAnchor:self.playPauseButton.superview.centerXAnchor],
        [self.playPauseButton.centerYAnchor constraintEqualToAnchor:self.playPauseButton.superview.centerYAnchor constant:-kOuterEdgeMargin],
        [self.playPauseButton.widthAnchor constraintEqualToConstant:self.playPauseButton.buttonSize.width],
        [self.playPauseButton.heightAnchor constraintEqualToAnchor:self.playPauseButton.widthAnchor],

        [self.subscribeButton.centerXAnchor constraintEqualToAnchor:self.subscribeButton.superview.centerXAnchor],
        [self.subscribeButton.bottomAnchor constraintEqualToAnchor:self.subscribeButton.superview.bottomAnchor constant:-(self.bottomOverlay.size.height - self.subscribeButton.image.size.height)/3],
        [self.subscribeButton.widthAnchor constraintEqualToConstant:NSWidth(self.subscribeButton.frame)],
        [self.subscribeButton.heightAnchor constraintEqualToAnchor:self.subscribeButton.widthAnchor],

    ]];

    // In the corner, at the height the follow button stands at, which keeps that one centred on the
    // cover and puts this one where a second action belongs rather than beside the first.
    if (self.shareButton) {
        [NSLayoutConstraint activateConstraints:@[
            [self.shareButton.centerYAnchor constraintEqualToAnchor:self.subscribeButton.centerYAnchor],
            [self.shareButton.rightAnchor constraintEqualToAnchor:self.shareButton.superview.rightAnchor constant:-kInnerEdgeMargin],
            [self.shareButton.widthAnchor constraintEqualToAnchor:self.subscribeButton.widthAnchor],
            [self.shareButton.heightAnchor constraintEqualToAnchor:self.shareButton.widthAnchor],
        ]];
    }
}

// The button offers the action that is available rather than the state it is in: a thumb up whilst the
// podcast is not subscribed, a thumb down whilst it is.
- (NSString *)subscribeActionDescription {
    return ([PFUser.currentUser isSubscribedToChannel:self.channel]
            ? NSLocalizedString(@"Unsubscribe from this podcast", @"Grid item overlay symbol")
            : NSLocalizedString(@"Subscribe to this podcast", @"Grid item overlay symbol"));
}

// The mark rather than a shape behind it, so it stays something laid on the cover and not a button
// stuck onto it.
- (NSImage *)subscribeSymbol {
    let isSubscribed = [PFUser.currentUser isSubscribedToChannel:self.channel];
    let symbolName = (isSubscribed ? @"hand.thumbsdown.fill" : @"hand.thumbsup.fill");

    // White whatever the appearance, and the width the badge on the corner carries, so the two marks on
    // one cover are plainly the same thing at two sizes.
    return [NSImage circledSymbolNamed:symbolName
                              diameter:kLWOverlayButtonDiameter
                        glyphPointSize:kLWOverlayButtonGlyphPointSize
                             fillColor:NSColor.subscriptionColor
                              rimColor:NSColor.whiteColor
                              rimWidth:kLWGridItemBadgeOutlineWidth
                           description:self.subscribeActionDescription];
}

- (void)updateSubscribeButton {
    self.subscribeButton.image = self.subscribeSymbol;
    self.subscribeButton.toolTip = self.subscribeActionDescription;
}

// MARK: - Notifications

- (void)performPlayPauseButtonOnState:(NSNotification *)note {
    LWChannel *playingChannel = note.userInfo[kUserInfoPlayingChannelKey];
    if ([self.channel memberWithId:playingChannel.channelId]) {
        self.playPauseButton.state = NSControlStateValueOn;
    }
}

- (void)performPlayPauseButtonOffState:(NSNotification *)note {
    LWChannel *playingChannel = note.userInfo[kUserInfoPlayingChannelKey];
    if ([self.channel memberWithId:playingChannel.channelId]) {
        self.playPauseButton.state = NSControlStateValueOff;
    }
}

- (void)handlePlayerDidChangedChannelNotification:(NSNotification *)note {
    LWChannel *playingChannel = note.userInfo[kUserInfoPlayingChannelKey];
    LWChannel *replacedChannel = note.userInfo[kUserInfoReplacedChannelKey];
    // The new one first, because one registration of a podcast can take over from another.
    if ([self.channel memberWithId:playingChannel.channelId]) {
        self.playPauseButton.state = NSControlStateValueOn;
    }
    else if ([self.channel memberWithId:replacedChannel.channelId]) {
        self.playPauseButton.state = NSControlStateValueOff;
    }
}

- (void)handleChannelSubscriptionUpdatedNotification:(NSNotification *)note {
    [self updateSubscribeButton];
}

// MARK: - Custom Accessors

- (void)setChannel:(LWChannel *)channel {
    _channel = channel;
    self.playPauseButton.hidden = !channel.isLive;
    [self updateSubscribeButton];
}

- (void)setNeedsDisplay:(BOOL)needsDisplay {
    [super setNeedsDisplay:needsDisplay];
    self.playPauseButton.hidden = !self.channel.isLive;
}

- (NSRect)bottomOverlay {
    return NSMakeRect(NSMinX(self.bounds), NSMinY(self.bounds), NSWidth(self.bounds), kOverlayHeight);
}

// MARK: - NSView

- (void)drawRect:(NSRect)dirtyRect {
    NSColor* topGradientColor = [NSColor colorWithRed: 0 green: 0 blue: 0 alpha: 0];
    NSColor* middleGradientColor = [NSColor colorWithRed: 0 green: 0 blue: 0 alpha: 0.5];
    NSColor* bottomGradientColor = [NSColor colorWithRed: 0 green: 0 blue: 0 alpha: 0.85];
    NSColor* overlayGradientColor = [NSColor colorWithRed: 0 green: 0 blue: 0 alpha: 0.12];
    NSColor* overlayGradientColor2 = [NSColor colorWithRed: 0 green: 0 blue: 0 alpha: 0.3];

    //// Gradient Declarations
    NSGradient* overlayGradient = [[NSGradient alloc] initWithColorsAndLocations:
                                   bottomGradientColor, 0.10,
                                   [bottomGradientColor blendedColorWithFraction: 0.5 ofColor: middleGradientColor], 0.19,
                                   middleGradientColor, 0.28,
                                   [middleGradientColor blendedColorWithFraction: 0.5 ofColor: overlayGradientColor2], 0.36,
                                   overlayGradientColor2, 0.47,
                                   overlayGradientColor, 0.71,
                                   topGradientColor, 0.96, nil];

    //// overlay Drawing
    CGFloat overlayCornerRadius = self.superview.layer.cornerRadius;
    NSRect overlayRect = NSMakeRect(NSMinX(self.bottomOverlay), NSMinY(self.bottomOverlay), NSWidth(self.bottomOverlay), kOverlayHeight);
    NSRect overlayInnerRect = NSInsetRect(overlayRect, overlayCornerRadius, overlayCornerRadius);
    NSBezierPath* overlayPath = [NSBezierPath bezierPath];
    [overlayPath appendBezierPathWithArcWithCenter: NSMakePoint(NSMinX(overlayInnerRect), NSMinY(overlayInnerRect)) radius: overlayCornerRadius startAngle: 180 endAngle: 270];
    [overlayPath appendBezierPathWithArcWithCenter: NSMakePoint(NSMaxX(overlayInnerRect), NSMinY(overlayInnerRect)) radius: overlayCornerRadius startAngle: 270 endAngle: 360];
    [overlayPath lineToPoint: NSMakePoint(NSMaxX(overlayRect), NSMaxY(overlayRect))];
    [overlayPath lineToPoint: NSMakePoint(NSMinX(overlayRect), NSMaxY(overlayRect))];
    [overlayPath closePath];
    [overlayGradient drawInBezierPath: overlayPath angle: 90];
}

@end
