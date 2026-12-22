//
//  Created by Frank Gregor on 15/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerView.h"
#import "LWSpectrumView.h"
#import "LWPlayerView_Private.h"
#import "LWChannel.h"
#import "LWPlayerPlayPauseButton.h"
#import "LWPlayerStopButton.h"
#import "LWPlayerVolumeControl.h"
#import "LWPlayerAirPlayControl.h"
#import "LWPlayerImageView.h"
#import "LWPlayerTint.h"
#import "LWScrollingLabel.h"
#import "LWImageCache.h"

#import "NSColor+Podlive.h"
#import "NSFont+Podlive.h"
#import "NSImage+Podlive.h"
#import "NSImageView+Podlive.h"
#import "NSString+Podlive.h"
#import "NSTextField+Tools.h"
#import "NSUserDefaults+Podlive.h"
#import "NSView+Podlive.h"


// How firmly the colour of what is playing is laid over the frosted glass.
static const CGFloat kTintWashOpacity = 0.44;

// How tall the analyser stands, centred in the bar. Taller than the room between the title and the top
// edge it used to fill, and no longer tied to either, so the row of bars reads as a thing of its own.
static const CGFloat kSpectrumHeight = 30.0;

/**
 Whether the player offers AirPlay at all.

 The button needs `com.apple.security.network.server` in `Podlive.entitlements` whilst this is YES.
 PlayableAirplay binds timing and control sockets before the receivers can start a session, and a
 sandbox without that entitlement was measured refusing the bind with EPERM.

 Set to NO, the button is not built, the row closes up behind it, and the list that would ask for
 local network access is never opened, so no permission is requested for a feature nobody can see.
 Nothing else has to change with it.
 */
static const BOOL kPlayerOffersAirPlay = YES;


@interface LWExterminateButton : LWBaseButton
@end

@implementation LWExterminateButton

- (void)drawRect:(NSRect)dirtyRect {
    [self drawSymbolNamed:(self.state == NSControlStateValueOn ? @"waveform.circle.fill" : @"waveform.circle")
              description:@"Exterminate"];
}

- (id)accessibilityValue {
    return @(self.state);
}

- (BOOL)accessibilityPerformPress {
    if (!self.actionHandler) {
        return NO;
    }
    self.actionHandler(self);
    return YES;
}

@end

@interface LWPlayerView ()
@property (nonatomic) NSView *contentContainer;
@property (nonatomic) NSImageView *coverart;
@property (nonatomic) LWPlayerImageView *listenerIcon;
@property (nonatomic) LWPlayerImageView *timeIcon;
@property (nonatomic) NSTextField *listenerTextField;
@property (nonatomic) LWScrollingLabel *titleLabel;
@property (nonatomic) NSTextField *timeTextField;
@property (nonatomic) LWPlayerPlayPauseButton *playPauseButton;
@property (nonatomic) LWPlayerVolumeControl *volumeControl;
@property (nonatomic) LWPlayerAirPlayControl *airPlayControl;
@property (nonatomic) NSView *tintWash;

// One of the two is in force at any moment: the title ends at the analyser whilst it is shown, and at
// the play button whilst it is not.
@property (nonatomic) NSLayoutConstraint *titleEndsAtSpectrum;
@property (nonatomic) NSLayoutConstraint *titleEndsAtButtons;
@end

/**
 An image view that stays a circle.

 The radius has to be set where the size is known to have settled, which is here. Set from the player's
 own -layout it was read whilst the artwork still measured nothing, came out as zero, and stayed there,
 because the bar around it was not laid out again afterwards.
 */
// Closer to the edge of the bar than anything else in it. A circle set the same distance in as a
// rectangle reads as sitting further in, because only its nearest point comes that close, so it takes
// a smaller gap to look like the same one.
static const CGFloat kPlayerCoverartMargin = 4.0;


@interface LWRoundImageView : NSImageView
@end

@implementation LWRoundImageView

- (void)setFrameSize:(NSSize)newSize {
    [super setFrameSize:newSize];

    self.layer.cornerRadius = newSize.height / 2;
}

- (void)layout {
    [super layout];

    self.layer.cornerRadius = NSHeight(self.bounds) / 2;

}

@end


@implementation LWPlayerView

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    _channel = nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;

    [self addContentContainer];
    [self addFrostedBackground];
    [self addTintWash];
    [self setupUI];
    [self setupConstraints];
    [self setupNotifications];

    return self;
}

// The content follows the bar's height so its frosted background stays a capsule when resized.
- (void)layout {
    [super layout];

    let cornerRadius = NSHeight(self.bounds) / 2;
    self.contentContainer.layer.cornerRadius = cornerRadius;
    [self updateBorder];
}

// Translucent white brightens the actual glass and cover tint, without replacing their color.
- (void)updateBorder {
    let appearance = [self.effectiveAppearance
        bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];
    let dark = [appearance isEqualToString:NSAppearanceNameDarkAqua];
    self.contentContainer.layer.borderColor = [NSColor colorWithWhite:1.0 alpha:(dark ? 0.14 : 0.35)].CGColor;
    self.contentContainer.layer.borderWidth = 1.0 / MAX(self.window.backingScaleFactor, 1.0);
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    [self updateBorder];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self updateBorder];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self updateBorder];
}

// Background, tint and controls share one clipping boundary.
- (void)addContentContainer {
    let contentContainer = NSView.new;
    contentContainer.translatesAutoresizingMaskIntoConstraints = NO;
    contentContainer.wantsLayer = YES;
    contentContainer.layer.masksToBounds = YES;
    self.contentContainer = contentContainer;
    [self addSubview:contentContainer];

    [NSLayoutConstraint activateConstraints:@[
        [contentContainer.topAnchor constraintEqualToAnchor:self.topAnchor],
        [contentContainer.leftAnchor constraintEqualToAnchor:self.leftAnchor],
        [contentContainer.rightAnchor constraintEqualToAnchor:self.rightAnchor],
        [contentContainer.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
    ]];
}

// Frosted glass over whatever is behind it inside the window, which is the grid, so the podcasts show
// through blurred as they pass under the player.
- (void)addFrostedBackground {
    let frostedBackground = NSView.frostedBackgroundView;
    [self.contentContainer addSubview:frostedBackground positioned:NSWindowBelow relativeTo:nil];

    [NSLayoutConstraint activateConstraints:@[
        [frostedBackground.topAnchor constraintEqualToAnchor:self.contentContainer.topAnchor],
        [frostedBackground.leftAnchor constraintEqualToAnchor:self.contentContainer.leftAnchor],
        [frostedBackground.rightAnchor constraintEqualToAnchor:self.contentContainer.rightAnchor],
        [frostedBackground.bottomAnchor constraintEqualToAnchor:self.contentContainer.bottomAnchor],
    ]];
}

// The colour of whatever is playing, laid over the frosted glass rather than in place of it, so the
// grid still shows through blurred underneath and the bar still reads as glass. Short of opaque for the
// same reason: at full strength the blur is gone and the bar becomes a painted stripe.
- (void)addTintWash {
    let tintWash = NSView.new;
    tintWash.translatesAutoresizingMaskIntoConstraints = NO;
    tintWash.wantsLayer = YES;
    self.tintWash = tintWash;
    [self.contentContainer addSubview:tintWash];

    [NSLayoutConstraint activateConstraints:@[
        [tintWash.topAnchor constraintEqualToAnchor:self.contentContainer.topAnchor],
        [tintWash.leftAnchor constraintEqualToAnchor:self.contentContainer.leftAnchor],
        [tintWash.rightAnchor constraintEqualToAnchor:self.contentContainer.rightAnchor],
        [tintWash.bottomAnchor constraintEqualToAnchor:self.contentContainer.bottomAnchor],
    ]];

    [self updateTintWash];
}

- (void)updateTintWash {
    let tint = LWPlayerTint.sharedTint.color;

    self.tintWash.layer.backgroundColor = (tint
                                           ? [tint colorWithAlphaComponent:kTintWashOpacity].CGColor
                                           : NSColor.clearColor.CGColor);
}

- (void)setupUI {
    _coverart = LWRoundImageView.new;
    _coverart.wantsLayer = YES;

    // The view's own property rather than the layer's masksToBounds. AppKit writes this onto the layer
    // on every display pass, so a layer told to clip directly is told not to again a moment later, and
    // the artwork comes out square inside a round corner.
    _coverart.clipsToBounds = YES;
    _coverart.translatesAutoresizingMaskIntoConstraints = NO;
    _coverart.imageScaling = NSImageScaleProportionallyUpOrDown;
    [self.contentContainer addSubview:_coverart];


    _listenerIcon = [LWPlayerImageView viewWithSize:NSMakeSize(23.0, 23.0) imageType:LWPlayerImageTypeListener];
    [self.contentContainer addSubview:_listenerIcon];


    _timeIcon = [LWPlayerImageView viewWithSize:NSMakeSize(23.0, 23.0) imageType:LWPlayerImageTypeTimer];
    [self.contentContainer addSubview:_timeIcon];


    _exterminateButton = [LWExterminateButton buttonWithSize:NSMakeSize(32.0, 32.0) actionHandler:nil];
    _exterminateButton.style = LWBaseButtonStyleRound;
    _exterminateButton.toolTip = @"Exterminate";
    _exterminateButton.accessibilityElement = YES;
    _exterminateButton.accessibilityRole = NSAccessibilityCheckBoxRole;
    _exterminateButton.accessibilityLabel = @"Exterminate";
    [self.contentContainer addSubview:_exterminateButton];

    _playPauseButton = [LWPlayerPlayPauseButton buttonWithSize:NSMakeSize(32.0, 32.0) actionHandler:nil];
    _playPauseButton.borderWidth = 2.0;
    [self.contentContainer addSubview:_playPauseButton];

    _stopButton = [LWPlayerStopButton buttonWithSize:NSMakeSize(32.0, 32.0) actionHandler:nil];
    _stopButton.borderWidth = 2.0;
    [self.contentContainer addSubview:_stopButton];

    _volumeControl = [LWPlayerVolumeControl buttonWithSize:NSMakeSize(32.0, 32.0) actionHandler:nil];
    _volumeControl.borderWidth = 2.0;
    [self.contentContainer addSubview:_volumeControl];

    if (kPlayerOffersAirPlay) {
        _airPlayControl = [LWPlayerAirPlayControl buttonWithSize:NSMakeSize(32.0, 32.0) actionHandler:nil];
        _airPlayControl.borderWidth = 2.0;
        [self.contentContainer addSubview:_airPlayControl];
    }


    _titleLabel = LWScrollingLabel.new;
    _titleLabel.font = [NSFont fontWithName:NSFont.podliveMediumFontName size:18.0];
    [self.contentContainer addSubview:_titleLabel];


    _spectrumView = LWSpectrumView.new;
    _spectrumView.translatesAutoresizingMaskIntoConstraints = NO;
    _spectrumView.style = NSUserDefaults.standardUserDefaults.spectrumStyle;

    // Clicking the bars changes how they are drawn. There is nothing else in the bar to click there, and
    // a switch in the settings for something this small would be a setting nobody finds.
    _spectrumView.clickHandler = ^{
        let defaults = NSUserDefaults.standardUserDefaults;
        defaults.spectrumStyle = (defaults.spectrumStyle == LWSpectrumStyleFromTheMiddle
                                  ? LWSpectrumStyleFromTheFloor
                                  : LWSpectrumStyleFromTheMiddle);
    };
    [self.contentContainer addSubview:_spectrumView];

    _listenerTextField = [self defaultTextField];
    _listenerTextField.font = [NSFont fontWithName:NSFont.podliveRegularFontName size:13.0];
    _listenerTextField.stringValue = @"";
    [_listenerTextField sizeToFit];
    [self.contentContainer addSubview:_listenerTextField];


    _timeTextField = [self defaultTextField];
    _timeTextField.font = [NSFont fontWithName:NSFont.podliveRegularFontName size:13.0];
    _timeTextField.stringValue = @"00:00:00";
    [_timeTextField sizeToFit];
    [self.contentContainer addSubview:_timeTextField];
}

- (void)setupNotifications {
    let nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(handlePlayerDidStartPlayingNotification:)           name:LWPlayerDidStartPlayingNotification object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidResumePlayingNotification:)          name:LWPlayerDidResumePlayingNotification object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidPausePlayingNotification:)           name:LWPlayerDidPausePlayingNotification object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidStopPlayingNotification:)            name:LWPlayerDidStopPlayingNotification object:nil];
    [nc addObserver:self selector:@selector(handlePlayerDidChangedChannelNotification:)         name:LWPlayerDidChangedChannelNotification object:nil];
    [nc addObserver:self selector:@selector(handlePushNotificationChannelListenerCountUpdated:) name:LWPushNotificationChannelListenerCountUpdated object:nil];
    [nc addObserver:self selector:@selector(handleDidChangePlayerTintNotification:)            name:LWDidChangePlayerTintNotification object:nil];
    [nc addObserver:self selector:@selector(handleDidChangeSpectrumStyleNotification:)          name:LWDidChangeSpectrumStyleNotification object:nil];
}

- (void)setupConstraints {
    // The row ends at the AirPlay button where there is one, and at the volume control where there is
    // not, so nothing is left standing in a gap the button used to fill.
    let volumeEndsTheRow = (self.airPlayControl
                            ? [self.volumeControl.rightAnchor constraintEqualToAnchor:self.airPlayControl.leftAnchor
                                                                             constant:-kInnerEdgeMargin]
                            : [self.volumeControl.rightAnchor constraintEqualToAnchor:self.volumeControl.superview.rightAnchor
                                                                             constant:-kOuterEdgeMargin]);

    let constraints = [NSMutableArray<NSLayoutConstraint *> arrayWithArray:@[
        // Inset by the same amount on three sides, which leaves the round cover art concentric with
        // the rounded end of the bar and an even gap between the two.
        [self.coverart.topAnchor constraintEqualToAnchor:self.coverart.superview.topAnchor constant:kPlayerCoverartMargin],
        [self.coverart.bottomAnchor constraintEqualToAnchor:self.coverart.superview.bottomAnchor constant:-kPlayerCoverartMargin],
        [self.coverart.leftAnchor constraintEqualToAnchor:self.coverart.superview.leftAnchor constant:kPlayerCoverartMargin],
        [self.coverart.widthAnchor constraintEqualToAnchor:self.coverart.heightAnchor],

        [self.volumeControl.centerYAnchor constraintEqualToAnchor:self.stopButton.superview.centerYAnchor],
        volumeEndsTheRow,
        [self.volumeControl.widthAnchor constraintEqualToConstant:self.volumeControl.buttonSize.width],
        [self.volumeControl.heightAnchor constraintEqualToAnchor:self.volumeControl.widthAnchor],

        [self.stopButton.centerYAnchor constraintEqualToAnchor:self.stopButton.superview.centerYAnchor],
        [self.stopButton.rightAnchor constraintEqualToAnchor:self.volumeControl.leftAnchor constant:-kInnerEdgeMargin],
        [self.stopButton.widthAnchor constraintEqualToConstant:self.stopButton.buttonSize.width],
        [self.stopButton.heightAnchor constraintEqualToAnchor:self.stopButton.widthAnchor],

        [self.exterminateButton.centerYAnchor constraintEqualToAnchor:self.playPauseButton.centerYAnchor],
        [self.exterminateButton.rightAnchor constraintEqualToAnchor:self.playPauseButton.leftAnchor constant:-kInnerEdgeMargin],
        [self.exterminateButton.widthAnchor constraintEqualToAnchor:self.playPauseButton.widthAnchor],
        [self.exterminateButton.heightAnchor constraintEqualToAnchor:self.playPauseButton.heightAnchor],

        [self.playPauseButton.centerYAnchor constraintEqualToAnchor:self.playPauseButton.superview.centerYAnchor],
        [self.playPauseButton.rightAnchor constraintEqualToAnchor:self.stopButton.leftAnchor constant:-kInnerEdgeMargin],
        [self.playPauseButton.widthAnchor constraintEqualToConstant:self.playPauseButton.buttonSize.width],
        [self.playPauseButton.heightAnchor constraintEqualToAnchor:self.playPauseButton.widthAnchor],

        [self.titleLabel.leftAnchor constraintEqualToAnchor:self.coverart.rightAnchor constant:kOuterEdgeMargin/2],
        [self.titleLabel.bottomAnchor constraintEqualToAnchor:self.titleLabel.superview.bottomAnchor constant:-kOuterEdgeMargin/2],

        // Symbol and text meet on the line the capitals stand between, not on the middles of their
        // boxes: a text field's box holds room for descenders that "12:34" never uses, so centring the
        // boxes leaves the figures sitting low beside the symbol.
        [self.timeIcon.leftAnchor constraintEqualToAnchor:self.coverart.rightAnchor constant:kInnerEdgeDoubleMargin-4],
        [self.timeIcon.topAnchor constraintEqualToAnchor:self.timeIcon.superview.topAnchor constant:kOuterEdgeMargin/2],

        [self.timeTextField.leftAnchor constraintEqualToAnchor:self.timeIcon.rightAnchor constant:kInnerEdgeMargin/2],
        [self.timeTextField.firstBaselineAnchor constraintEqualToAnchor:self.timeIcon.centerYAnchor
                                                               constant:self.timeTextField.font.capHeight/2],

        [self.listenerIcon.centerYAnchor constraintEqualToAnchor:self.timeIcon.centerYAnchor],
        [self.listenerIcon.leftAnchor constraintEqualToAnchor:self.timeIcon.rightAnchor constant:kOuterEdgeMargin*4],

        [self.listenerTextField.leftAnchor constraintEqualToAnchor:self.listenerIcon.rightAnchor constant:kInnerEdgeMargin/2],
        [self.listenerTextField.firstBaselineAnchor constraintEqualToAnchor:self.listenerIcon.centerYAnchor
                                                                   constant:self.listenerTextField.font.capHeight/2],

        // The room left beside what is being counted, between it and the buttons, and in the middle of
        // the bar rather than in its upper half.
        [self.spectrumView.leftAnchor constraintEqualToAnchor:self.listenerTextField.rightAnchor constant:kOuterEdgeMargin],
        [self.spectrumView.rightAnchor constraintEqualToAnchor:self.exterminateButton.leftAnchor constant:-kOuterEdgeMargin],
        [self.spectrumView.centerYAnchor constraintEqualToAnchor:self.spectrumView.superview.centerYAnchor],
        [self.spectrumView.heightAnchor constraintEqualToConstant:kSpectrumHeight],
    ]];

    if (self.airPlayControl) {
        [constraints addObjectsFromArray:@[
            [self.airPlayControl.centerYAnchor constraintEqualToAnchor:self.airPlayControl.superview.centerYAnchor],
            [self.airPlayControl.rightAnchor constraintEqualToAnchor:self.airPlayControl.superview.rightAnchor constant:-kOuterEdgeMargin],
            [self.airPlayControl.widthAnchor constraintEqualToConstant:self.airPlayControl.buttonSize.width],
            [self.airPlayControl.heightAnchor constraintEqualToAnchor:self.airPlayControl.widthAnchor],
        ]];
    }

    [NSLayoutConstraint activateConstraints:constraints];

    // Held apart from the rest, because which of the two is in force changes whilst the bar is standing.
    self.titleEndsAtSpectrum = [self.titleLabel.rightAnchor constraintEqualToAnchor:self.spectrumView.leftAnchor constant:-kInnerEdgeMargin];
    self.titleEndsAtButtons = [self.titleLabel.rightAnchor constraintEqualToAnchor:self.exterminateButton.leftAnchor constant:-kInnerEdgeMargin];

    [self setSpectrumVisible:!self.spectrumView.isHidden];
}

/**
 Shows or hides the analyser, and gives the title the room that leaves.

 @param visible Whether the analyser is being shown.
 */
- (void)setSpectrumVisible:(BOOL)visible {
    self.spectrumView.hidden = !visible;

    self.titleEndsAtSpectrum.active = visible;
    self.titleEndsAtButtons.active = !visible;
}

// MARK: - Notifications

- (void)handlePlayerDidStartPlayingNotification:(NSNotification *)note {
    self.playPauseButton.state = NSControlStateValueOn;
}

- (void)handlePlayerDidResumePlayingNotification:(NSNotification *)note {
    self.playPauseButton.state = NSControlStateValueOn;
}

- (void)handlePlayerDidPausePlayingNotification:(NSNotification *)note {
    self.playPauseButton.state = NSControlStateValueOff;

    // Nothing is measured whilst the sound is held, so the bars are cleared rather than left standing
    // at whatever the last moment of the broadcast happened to be.
    self.spectrumView.bands = @[];
}

- (void)handlePlayerDidStopPlayingNotification:(NSNotification *)note {
    self.playPauseButton.state = NSControlStateValueOff;
    self.spectrumView.bands = @[];
}

- (void)handlePlayerDidChangedChannelNotification:(NSNotification *)note {
    LWChannel *playingChannel = note.userInfo[kUserInfoPlayingChannelKey];
    LWChannel *replacedChannel = note.userInfo[kUserInfoReplacedChannelKey];
    if ([playingChannel isEqual:self.channel]) {
        self.playPauseButton.state = NSControlStateValueOff;
    }
    else if([replacedChannel isEqual:self.channel]) {
        self.playPauseButton.state = NSControlStateValueOn;
    }
}

// Everything in the bar draws from one place, so telling that place to draw again is the whole of it.
// The controls that hold colours of their own are told as well, because none of them is redrawn by
// the bar being redrawn.
- (void)handleDidChangeSpectrumStyleNotification:(NSNotification *)note {
    self.spectrumView.style = NSUserDefaults.standardUserDefaults.spectrumStyle;
}

- (void)handleDidChangePlayerTintNotification:(NSNotification *)note {
    [self updateTintWash];

    [self setNeedsDisplay:YES];
    [self.volumeControl setNeedsDisplay:YES];
    [self.airPlayControl setNeedsDisplay:YES];
}

// MARK: - Push Notifications

// Written whenever the podcast on the bar is the one the count is about. Held against what the channel
// says it would never be written at all: the manager puts the new figure into the channel before it
// says so, which is what lets everything else ask the channel rather than read it out of the message.
- (void)handlePushNotificationChannelListenerCountUpdated:(NSNotification *)note {
    let userInfo      = note.userInfo;
    let listenerCount = [userInfo[kUserInfoListenerCountKey] integerValue];
    let channelId     = (NSString *)userInfo[kUserInfoChannelIdKey];

    if (![self.channel.channelId isEqualToString:channelId]) {
        return;
    }

    [self.listenerTextField setStringValue:[self listenerCountTextForCount:listenerCount] animated:YES];
}

// MARK: - Helper

- (NSTextField *)defaultTextField {
    return NSTextField.podliveLabel;
}

- (NSString *)listenerCountTextForCount:(NSInteger)listenerCount {
    let formatString = (listenerCount == 1 ? [NSString listenerCountSingularFormatString] : [NSString listenerCountPluralFormatString]);
    return [NSString stringWithFormat:formatString, listenerCount];
}

// MARK: - Custom Accessors

- (void)setChannel:(LWChannel *)channel {
    _channel = channel;

    self.timeTextField.stringValue = @"00:00:00";
    [self.titleLabel setStringValue:(self.channel.name ?: @"") animated:YES];

    // Inset by the same margin at the top and the bottom of the bar, which is what its constraints say.
    let coverEdge = kLWPlayerViewHeight - 2 * kPlayerCoverartMargin;

    @weakify(self);
    let request = [self.coverart beginCoverRequest];
    [NSImage loadCoverOfChannel:self.channel
                        drawnAt:coverEdge
               placeholderImage:NSImage.channelPlaceholder
                prefetchHandler:^(NSImage *cachedImage) {
                    @strongify(self);
                    if (cachedImage && [self.coverart isCurrentCoverRequest:request]) {
                        [self.coverart crossfadeToImage:cachedImage completion:nil];
                        [LWPlayerTint.sharedTint takeColorFromCover:cachedImage];
                    }
                }
                fetchCompletion:^(NSImage *fetchedImage, BOOL isCached) {
                    @strongify(self);
                    if (![self.coverart isCurrentCoverRequest:request]) return;
                    [self.coverart crossfadeToImage:fetchedImage completion:nil];
                    [LWPlayerTint.sharedTint takeColorFromCover:fetchedImage];
                }];

    [self.channel.parseObject fetchInBackgroundWithBlock:^(PFObject *object, NSError *error) {
        if (!error) {
            @strongify(self);
            self.channel.listenerCount = [object[LWChannelFieldListenerCount] integerValue];
            [self.listenerTextField setStringValue:[self listenerCountTextForCount:self.channel.listenerCount] animated:YES];
        }
    }];
}

// Everything in the bar takes the one foreground colour, which follows the appearance and the colour
// the bar is tinted in, and therefore has to be reapplied whenever the bar is redrawn.
- (void)drawRect:(NSRect)dirtyRect {
    let tint = LWPlayerTint.sharedTint;
    let foregroundColor = tint.foregroundColor;
    let hoverColor = tint.hoverForegroundColor;

    self.timeIcon.tintColor                 = foregroundColor;
    self.listenerIcon.tintColor             = foregroundColor;

    self.titleLabel.textColor               = foregroundColor;
    self.listenerTextField.textColor        = foregroundColor;
    self.timeTextField.textColor            = foregroundColor;

    self.exterminateButton.tintColor        = foregroundColor;
    self.exterminateButton.tintHighlightColor = hoverColor;

    self.playPauseButton.tintColor          = foregroundColor;
    self.playPauseButton.tintHighlightColor = hoverColor;

    self.stopButton.tintColor               = foregroundColor;
    self.stopButton.tintHighlightColor      = hoverColor;

    self.volumeControl.tintColor            = foregroundColor;
    self.volumeControl.tintHighlightColor   = hoverColor;

    self.airPlayControl.tintColor           = foregroundColor;
    self.airPlayControl.tintHighlightColor  = hoverColor;

    self.spectrumView.tintColor             = foregroundColor;
}

@end
