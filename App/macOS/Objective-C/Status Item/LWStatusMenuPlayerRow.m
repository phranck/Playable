//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWStatusMenuPlayerRow.h"
#import "LWStatusMenuCard.h"

#import "LWChannel.h"
#import "LWPlayerPlayPauseButton.h"
#import "LWPlayerTint.h"
#import "LWPlayerStopButton.h"
#import "LWSpectrumView.h"

#import "NSImage+Playable.h"
#import "NSImageView+Playable.h"
#import "NSUserDefaults+Playable.h"

// Stated as a macro, because the cover is worked out from it and a constant cannot be built from
// another constant in C.
#define kPlayerRowHeight 40.0

const CGFloat kLWStatusMenuPlayerRowHeight = kPlayerRowHeight;

// The cover is as tall as the row, because the row is the mini player and the cover is what it is of.
static const CGFloat kCoverEdgeLength = kPlayerRowHeight;

// The two controls, at the size a symbol still reads at in a menu.
const CGFloat kLWStatusMenuPlayerControlEdgeLength = 26.0;

// What stands between the cover, the sound and the controls.
const CGFloat kLWStatusMenuPlayerRowSpacing = 10.0;

// How thick a single bar is drawn here. The strip spans everything between the cover and the controls,
// and the bars are a comb across it rather than a row of blocks. The room each one is given comes to
// about ten points, so this leaves a little under half of it as the gap.
const CGFloat kLWStatusMenuPlayerBarWidth = 6.0;

// How far the analyser is held off the top and the bottom of the row, so the bars read as a strip
// inside it rather than as something filling it.
const CGFloat kLWStatusMenuPlayerBarInset = 6.0;

// How firmly the colour of what is playing is laid over the card's material. Lighter than the player
// bar in the window takes it, because a card in the menu bar is small and a colour at that strength
// turns it into a block.
const CGFloat kLWStatusMenuPlayerWashOpacity = 0.45;


@interface LWStatusMenuPlayerRow ()
@property (nonatomic, strong) LWChannel *channel;
@property (nonatomic, strong) NSImageView *coverView;
@property (nonatomic, strong) LWSpectrumView *spectrumView;
@property (nonatomic, strong) LWPlayerPlayPauseButton *playPauseButton;
@property (nonatomic, strong) LWPlayerStopButton *stopButton;
/// Keep the token with the playback session that issued it.
@property (nonatomic, strong) LWPlaybackSession *session;
/// Recheck the shared preference whenever the panel appears or the setting changes.
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nullable, nonatomic, strong) id spectrumWatcherToken;
@end

@implementation LWStatusMenuPlayerRow

+ (instancetype)rowForChannel:(LWChannel *)channel {
    LWStatusMenuPlayerRow *row = LWStatusMenuPlayerRow.new;
    row.channel = channel;
    row.session = LWPlayer.sharedInstance;
    row.defaults = NSUserDefaults.standardUserDefaults;
    [row setupUI];
    [row setupNotifications];
    [row updateSpectrumWatching];
    [row updatePlayPauseState];

    return row;
}

- (instancetype)init {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.wantsLayer = YES;

    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];

    if (self.spectrumWatcherToken) {
        [_session removeSpectrumWatcher:_spectrumWatcherToken];
    }
}

// MARK: - Setup

- (void)setupUI {
    let coverView = NSImageView.playableRoundedImageView;
    [coverView setCoverOfChannel:self.channel
                         drawnAt:kCoverEdgeLength
                     placeholder:NSImage.channelPlaceholder
                        animated:NO];

    // The cover stands in the card's own corner, one card padding in on three sides, so its curve is the
    // card's own less that distance. That is what holds the gap between the two curves the same the
    // whole way round, and at this size it comes out as the rounded square it looks like rather than as
    // a rectangle with the corners taken off.
    coverView.layer.cornerRadius = kLWStatusMenuInnerCornerRadius;

    self.coverView = coverView;
    [self addSubview:coverView];

    // The same colour the player bar in the window draws in, so the two show the same podcast in the
    // same colour. Untinted, the panel keeps its own, because the bar's colours are made for the dark
    // glass it sits on and not for a card.
    let tint = LWPlayerTint.sharedTint;
    let mark = (tint.color ? tint.foregroundColor : NSColor.secondaryLabelColor);
    let markHighlight = (tint.color ? tint.hoverForegroundColor : NSColor.labelColor);

    let spectrumView = LWSpectrumView.new;
    spectrumView.translatesAutoresizingMaskIntoConstraints = NO;
    spectrumView.barWidth = kLWStatusMenuPlayerBarWidth;

    // The same colour the rest of the mini player is drawn in, so the setting that decides whether the
    // player's own colour is carried by what stands on it decides this too. Tinted, that colour comes
    // already lifted to a brightness that stands on the card, which wears the very same colour as a wash.
    spectrumView.tintColor = (tint.color ? tint.foregroundColor : NSColor.controlTextColor);
    self.spectrumView = spectrumView;
    [self addSubview:spectrumView];

    let playPauseButton = [LWPlayerPlayPauseButton buttonWithSize:NSMakeSize(kLWStatusMenuPlayerControlEdgeLength, kLWStatusMenuPlayerControlEdgeLength)
                                                     actionHandler:^(__kindof LWBaseButton *button) {
        [LWPlayer.sharedInstance togglePlayback];
    }];
    playPauseButton.tintColor = mark;
    playPauseButton.tintHighlightColor = markHighlight;
    self.playPauseButton = playPauseButton;
    [self addSubview:playPauseButton];

    let stopButton = [LWPlayerStopButton buttonWithSize:NSMakeSize(kLWStatusMenuPlayerControlEdgeLength, kLWStatusMenuPlayerControlEdgeLength)
                                           actionHandler:^(__kindof LWBaseButton *button) {
        [LWPlayer.sharedInstance stop];
    }];
    stopButton.tintColor = mark;
    stopButton.tintHighlightColor = markHighlight;
    self.stopButton = stopButton;
    [self addSubview:stopButton];

    [NSLayoutConstraint activateConstraints:@[
        [coverView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [coverView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [coverView.widthAnchor constraintEqualToConstant:kCoverEdgeLength],
        [coverView.heightAnchor constraintEqualToConstant:kCoverEdgeLength],

        [stopButton.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [stopButton.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [stopButton.widthAnchor constraintEqualToConstant:kLWStatusMenuPlayerControlEdgeLength],
        [stopButton.heightAnchor constraintEqualToConstant:kLWStatusMenuPlayerControlEdgeLength],

        [playPauseButton.trailingAnchor constraintEqualToAnchor:stopButton.leadingAnchor constant:-kLWStatusMenuPlayerRowSpacing / 2],
        [playPauseButton.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [playPauseButton.widthAnchor constraintEqualToConstant:kLWStatusMenuPlayerControlEdgeLength],
        [playPauseButton.heightAnchor constraintEqualToConstant:kLWStatusMenuPlayerControlEdgeLength],

        [spectrumView.leadingAnchor constraintEqualToAnchor:coverView.trailingAnchor constant:kLWStatusMenuPlayerRowSpacing],
        [spectrumView.trailingAnchor constraintEqualToAnchor:playPauseButton.leadingAnchor constant:-kLWStatusMenuPlayerRowSpacing],
        [spectrumView.topAnchor constraintEqualToAnchor:self.topAnchor constant:kLWStatusMenuPlayerBarInset],
        [spectrumView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-kLWStatusMenuPlayerBarInset],
    ]];
}

/// Transport and the switch for the bars can change while the panel stays open.
- (void)setupNotifications {
    let notificationCenter = NSNotificationCenter.defaultCenter;
    for (NSString *theName in @[ LWPlayerDidStartPlayingNotification,
                                LWPlayerDidResumePlayingNotification,
                                LWPlayerDidPausePlayingNotification,
                                LWPlayerDidStopPlayingNotification ]) {
        [notificationCenter addObserver:self selector:@selector(updatePlayPauseState) name:theName object:nil];
    }
    [notificationCenter addObserver:self selector:@selector(updateSpectrumWatching) name:LWDidChangeSpectrumSettingNotification object:nil];
}

- (void)setPanelVisible:(BOOL)panelVisible {
    _panelVisible = panelVisible;
    [self updateSpectrumWatching];
}

/// The row owns at most one subscription, independent of the status icon and audio output.
- (void)updateSpectrumWatching {
    self.spectrumView.hidden = !self.defaults.showsSpectrumAnalyzer;
    if (!self.panelVisible || self.spectrumView.hidden) {
        if (self.spectrumWatcherToken) {
            [self.session removeSpectrumWatcher:self.spectrumWatcherToken];
            self.spectrumWatcherToken = nil;
        }
        self.spectrumView.bands = @[];
        return;
    }
    if (self.spectrumWatcherToken) return;

    @weakify(self);
    self.spectrumWatcherToken = [self.session addSpectrumWatcher:^(NSArray<NSNumber *> *bands) {
        @strongify(self);
        if (self.spectrumWatcherToken) self.spectrumView.bands = bands;
    }];
}

// MARK: - Notifications

- (void)updatePlayPauseState {
    let player = self.session;
    let sounding = player.offersPause;

    self.playPauseButton.state = (sounding ? NSControlStateValueOn : NSControlStateValueOff);

    if (!sounding) {
        self.spectrumView.bands = @[];
    }
}

@end
