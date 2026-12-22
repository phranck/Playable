#import "LWPlayerPanel.h"
#import "LWLivePlayer.h"
#import "LWPlayerSpectrum.h"
#import "LWArtworkView.h"
#import "LWPodcastPresentation.h"
#import "LWCatalogViewController.h"

/// Mockup 54 uses a 61 point capsule around a 42 point cover.
static const CGFloat LWCompactHeight = 61;
/// Cover edge inside the compact capsule.
static const CGFloat LWCompactCover = 42;
/// Half the two gaps on each side of the small cover.
static const CGFloat LWCompactInset = 10;
/// Mockup 01 reserves this width for the mini player analyzer.
static const CGFloat LWCompactMeter = 66;
/// Each trailing transport in the mini player gets an independent touch region.
static const CGFloat LWCompactSlot = 51;
/// Minimum square touch area for secondary buttons.
static const CGFloat LWTouch = 44;
/// Diameter and center spacing of the full controls in mockup 05.
static const CGFloat LWPrimary = 58;
/// Stop is one step to the left of the center.
static const CGFloat LWStopOffset = 69;
/// Exterminate sits farther out on the same row.
static const CGFloat LWRepairOffset = 127;
/// Distance between the bottom of the full panel and the main transport center.
static const CGFloat LWTransportBottom = 104;
/// Distance to the center of the slider.
static const CGFloat LWSliderBottom = 40;
/// Clock center distance, independent of the height above it.
static const CGFloat LWClockBottom = 156;
/// Panel height with the analyzer off in mockup 49.
static const CGFloat LWBaseHeight = 184;
/// Extra height for the live meter or connection state.
static const CGFloat LWStatusHeight = 70;
/// The full player leaves equal insets on both sides of the analyzer.
static const CGFloat LWMeterInset = 32;
/// The meter leaves headroom for marks above a loud band.
static const CGFloat LWMeterTop = 13;
/// The full panel keeps its corners when the meter collapses.
static const CGFloat LWPanelRadius = 32;
/// The full panel leaves a smaller margin beside the endpoint speakers.
static const CGFloat LWVolumeInset = 16;

/// Maximum square edge in points in mockup 05. Both presentations share this decode.
static const CGFloat LWReferenceCover = 303;

/// The mini player owns one full-resolution binding through expansion and collapse.
@interface LWPlayerArtwork : LWArtworkView
/// The latest full screen presentation can disappear while a request is pending.
@property (nonatomic, weak) UIImageView *mirror;
@end

@implementation LWPlayerArtwork

/// Copy the complete presentation, including fallback and placeholder styling.
- (void)updateMirror {
    if (!self.mirror) return;
    if (self.mirror.image != self.image) LWCrossfade(self.mirror);
    self.mirror.contentMode = self.contentMode;
    self.mirror.backgroundColor = self.backgroundColor;
    self.mirror.tintColor = self.tintColor;
    self.mirror.image = self.image;
}

/**
 Sends even a late fallback to the current presentation after the binding checks identity.
 @param image Decoded cover or placeholder chosen by `LWArtworkView`.
 */
- (void)setImage:(UIImage *)image {
    [super setImage:image];
    [self updateMirror];
}
@end

/// State transitions update existing controls so assistive focus and slider tracking survive updates.
@interface LWPlayerPanel ()
/// Shared session. Its lifetime does not depend on either layout being visible.
@property (nonatomic, strong) LWLivePlayer *player;
/// A compact panel has an expansion action and no full controls.
@property (nonatomic, copy) dispatch_block_t expand;
/// Only cover and title activate expansion, separate from the analyzer and transport.
@property (nonatomic, strong) UIButton *open;
/// Dedicated label avoids UIButton replacing a custom title frame during layout.
@property (nonatomic, strong) UILabel *title;
/// Miniature image with the same cancellation behavior as catalog cells.
@property (nonatomic, strong) LWPlayerArtwork *art;
/// The full controller supplies this action when a favorites selection is available.
@property (nonatomic, strong) UIButton *favoriteButton;
/// The full layout displays elapsed time even with its spectrum switched off.
@property (nonatomic, strong) UILabel *clock;
/// Waiting, paused or interrupted status, replacing the spectrum.
@property (nonatomic, strong) UILabel *message;
/// The same action pauses, resumes or retries according to current session state.
@property (nonatomic, strong) UIButton *primary;
/// Remains available while connecting and after connection loss.
@property (nonatomic, strong) UIButton *stopButton;
/// Visible only while the primary action is unavailable.
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
/// The meter owns its subscription, never the audio connection.
@property (nonatomic, strong) LWPlayerSpectrum *spectrum;
/// Independent speech repair toggle in the full layout.
@property (nonatomic, strong) UIButton *repair;
/// Only local gain is bound to this slider.
@property (nonatomic, strong) UISlider *volume;
/// The previous status distinguishes a transport change from a slider update.
@property (nonatomic) LWPlayerStatus displayedStatus;
/// Previous channel identity for transitions even if the status stays the same.
@property (nonatomic, copy) NSString *displayedIdentifier;
@end

@implementation LWPlayerPanel

- (instancetype)initWithPlayer:(LWLivePlayer *)player {
    return [self initWithPlayer:player favoriteButton:nil];
}

- (instancetype)initWithPlayer:(LWLivePlayer *)player favoriteButton:(UIButton *)favoriteButton {
    self = [self initWithPlayer:player compactAction:nil];
    if (self && favoriteButton) {
        _favoriteButton = favoriteButton;
        [self addSubview:favoriteButton];
    }
    return self;
}

- (instancetype)initWithPlayer:(LWLivePlayer *)player expand:(dispatch_block_t)expand {
    NSParameterAssert(expand);
    return [self initWithPlayer:player compactAction:expand];
}

/// Build a single set of transport buttons for either layout and take up an already active connection.
- (instancetype)initWithPlayer:(LWLivePlayer *)player compactAction:(dispatch_block_t)expand {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _player = player;
    _expand = [expand copy];
    _displayedStatus = LWPlayerStatusUndefined;
    self.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.tintColor = UIColor.labelColor;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _primary = [self button:nil action:@selector(activateTransport)];
    _stopButton = [self button:@"stop.fill" action:@selector(stopPlayback)];
    _stopButton.accessibilityLabel = NSLocalizedStringFromTable(@"Stop", @"Playback", @"Stop live playback");
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _spinner.accessibilityLabel = NSLocalizedStringFromTable(@"Connecting…", @"Playback", @"Connection status");
    [self addSubview:_spinner];
    _spectrum = [[LWPlayerSpectrum alloc] initWithPlayer:player compact:expand != nil];
    [self addSubview:_spectrum];
    _message = [self label];
    if (expand) [self installExpansion];
    else [self installFullControls];
    /// Clock updates never trigger a new artwork subscription or a layout transition.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh:) name:LWPlaybackDidChangeNotification object:player];
    if (!expand) [center addObserver:self selector:@selector(updateClock:) name:LWPlaybackClockNotification object:player];
    [self refresh:nil];
    return self;
}

/// Symbol-only controls inherit the neutral foreground and get separate accessible names.
- (UIButton *)button:(NSString *)symbol action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    if (symbol) [button setImage:[UIImage systemImageNamed:symbol] forState:UIControlStateNormal];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:button];
    return button;
}

/// Centered labels use the same body size as the controls.
- (UILabel *)label {
    UILabel *label = UILabel.new;
    label.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    label.textAlignment = NSTextAlignmentCenter;
    label.adjustsFontForContentSizeCategory = YES;
    [self addSubview:label];
    return label;
}

/// The cover remains available for expansion even when the title area offers retry.
- (void)installExpansion {
    self.open = [self button:nil action:@selector(expandPlayer)];
    self.title = [self label];
    self.title.textAlignment = NSTextAlignmentNatural;
    self.title.isAccessibilityElement = NO;
    self.open.accessibilityLabel = NSLocalizedStringFromTable(@"Expand Player", @"Playback", @"Open full player");
    self.art = LWPlayerArtwork.new;
    self.art.clipsToBounds = YES;
    self.art.layer.cornerRadius = LWCompactInset / 2;
    [self.open addSubview:self.art];
    [self.open addSubview:self.title];
    self.message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
}

+ (CGFloat)coverEdge { return LWReferenceCover; }

- (void)mirrorArtworkIn:(UIImageView *)destination {
    self.art.mirror = destination;
    [self.art updateMirror];
}

/// The full controller installs the subscription action separately.
- (void)installFullControls {
    self.clock = [self label];
    self.clock.font = [UIFont monospacedDigitSystemFontOfSize:self.clock.font.pointSize weight:UIFontWeightSemibold];
    self.message.numberOfLines = 0;
    self.repair = [self button:@"waveform.circle" action:@selector(toggleRepair)];
    [self.repair setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26] forImageInState:UIControlStateNormal];
    self.repair.accessibilityLabel = NSLocalizedStringFromTable(@"Exterminate", @"Playback", @"Repair speech");
    self.volume = UISlider.new;
    self.volume.minimumValueImage = [UIImage systemImageNamed:@"speaker.fill"];
    self.volume.maximumValueImage = [UIImage systemImageNamed:@"speaker.wave.3.fill"];
    self.volume.accessibilityLabel = NSLocalizedStringFromTable(@"Volume", @"Playback", @"Local output");
    [self.volume addTarget:self action:@selector(changeVolume) forControlEvents:UIControlEventValueChanged];
    [self addSubview:self.volume];
}

/// Changing presentation never mutates the stream.
- (void)expandPlayer { self.expand(); }
/// Stop is valid during every visible state, including connection setup.
- (void)stopPlayback { [self.player stop]; }
/// The waiting state has no primary action even when invoked by assistive input.
- (void)activateTransport {
    if (self.player.status == LWPlayerStatusPlaying) [self.player pause];
    else [self.player resumeLive];
}
/// Speech repair runs before the analyzer and remains independent of its visibility.
- (void)toggleRepair { self.player.exterminateEnabled = !self.player.exterminateEnabled; }
/// The session persists the normalized value against the current channel.
- (void)changeVolume { self.player.localVolume = self.volume.value; }

/// Keep the clock fixed at zero while waiting, including after a retry.
- (void)updateClock:(NSNotification *)note {
    NSInteger seconds = (NSInteger)self.player.elapsed;
    NSString *value = [NSString stringWithFormat:@"%02ld:%02ld:%02ld", (long)(seconds / 3600), (long)(seconds / 60 % 60), (long)(seconds % 60)];
    if (![self.clock.text isEqual:value]) {
        LWCrossfade(self.clock);
        self.clock.text = value;
    }
}

/// Only connecting and pause replace the meter with passive feedback. Retry remains an explicit button.
- (void)updateTransport {
    BOOL waiting = self.player.status == LWPlayerStatusWaiting;
    BOOL playing = self.player.status == LWPlayerStatusPlaying;
    BOOL failed = self.player.status == LWPlayerStatusEnded;
    NSString *retry = NSLocalizedStringFromTable(@"Try Again", @"Playback", @"Reconnect live");
    NSString *reason = NSLocalizedStringFromTable(@"Connection interrupted", @"Playback", @"Live stream disconnected");
    self.message.text = failed ? reason : waiting ? self.spinner.accessibilityLabel : NSLocalizedStringFromTable(@"Paused", @"Playback", @"Paused state");
    self.message.hidden = playing || (self.expand && !failed);
    /// A new catalog can change retry eligibility without changing the transport state.
    BOOL enabled = !waiting && (playing || [self.player canPlayIdentifier:self.player.currentChannel.channelId]);
    if (enabled != self.primary.enabled) LWCrossfade(self.primary);
    self.primary.enabled = enabled;
    self.primary.isAccessibilityElement = !waiting;
    self.primary.accessibilityLabel = failed ? retry : playing ? NSLocalizedStringFromTable(@"Pause", @"Playback", @"Pause live playback")
                                                            : NSLocalizedStringFromTable(@"Play", @"Playback", @"Resume live playback");
    self.primary.accessibilityHint = failed ? reason : nil;
    self.primary.symbolAnimationEnabled = LWMotionForView(self) == LWViewMotionMove;
    [self.primary setTitle:failed ? retry : nil forState:UIControlStateNormal];
    self.primary.titleLabel.numberOfLines = 0;
    self.primary.titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.primary setImage:waiting || failed ? nil : [UIImage systemImageNamed:playing ? @"pause.fill" : @"play.fill"] forState:UIControlStateNormal];
    BOOL circle = !self.expand && !failed;
    self.primary.backgroundColor = circle ? UIColor.labelColor : UIColor.clearColor;
    self.primary.tintColor = circle ? self.backgroundColor : self.tintColor;
    self.primary.layer.cornerRadius = circle ? LWPrimary / 2 : 0;
    self.spinner.color = self.primary.tintColor;
    self.spinner.isAccessibilityElement = waiting && self.expand != nil;
    if (waiting) [self.spinner startAnimating];
    else [self.spinner stopAnimating];
}

/// Main-thread publication is synchronous so disabling analysis removes even hidden subscriptions immediately.
- (void)refresh:(NSNotification *)note {
    LWChannel *channel = self.player.currentChannel;
    BOOL transition = self.displayedStatus != self.player.status || ![self.displayedIdentifier isEqual:channel.channelId];
    BOOL meterChanged = self.player.status == LWPlayerStatusPlaying && self.spectrum.hidden == self.player.showsSpectrumAnalyzer;
    if (transition || meterChanged) LWCrossfade(self);
    if (!channel || !self.displayedIdentifier) {
        if (self.hidden != !channel) LWCrossfade(self.superview);
        self.hidden = !channel;
    }
    [self.spectrum refresh];
    self.displayedIdentifier = channel.channelId;
    self.displayedStatus = self.player.status;
    if (!channel) {
        [self.spinner stopAnimating];
        [self.art showArtworkForChannel:nil];
        return;
    }
    if (transition || self.player.status == LWPlayerStatusEnded || self.player.status == LWPlayerStatusPaused) [self updateTransport];
    if (self.expand) {
        self.open.accessibilityValue = [@[channel.podcastTitle, channel.audienceText] componentsJoinedByString:@", "];
    }
    if (self.expand && (transition || self.art.revision != self.player.artworkRevision)) {
        self.art.revision = self.player.artworkRevision;
        if (transition || self.art.pixelLimit == 0) {
            self.art.pixelLimit = [LWArtworkView pixelsForEdge:LWPlayerPanel.coverEdge scale:self.traitCollection.displayScale];
        }
        /// A synchronous cache hit on a new publication can change the cover without a status change.
        UIImage *previous = self.art.image;
        [self.art showArtworkForChannel:channel];
        if (!transition && previous != self.art.image) LWCrossfade(self.art);
        if (!transition && ![self.title.text isEqual:channel.podcastTitle]) LWCrossfade(self.title);
        self.title.text = channel.podcastTitle;
        self.title.hidden = self.player.status == LWPlayerStatusEnded;
    } else if (!self.expand) {
        [self updateClock:note];
        if (self.repair.selected != self.player.exterminateEnabled) LWCrossfade(self.repair);
        self.repair.symbolAnimationEnabled = LWMotionForView(self) == LWViewMotionMove;
        self.repair.selected = self.player.exterminateEnabled;
        [self.repair setImage:[UIImage systemImageNamed:self.repair.selected ? @"waveform.circle.fill" : @"waveform.circle"] forState:UIControlStateNormal];
        if (!self.volume.tracking) [self.volume setValue:self.player.localVolume animated:LWMotionForView(self) == LWViewMotionMove];
    }
    [self setNeedsLayout];
    [self invalidateIntrinsicContentSize];
}

/// Hiding a mounted mini player releases its watcher without waiting for a window change.
- (void)setHidden:(BOOL)hidden {
    if (hidden == self.hidden) return;
    [super setHidden:hidden];
    [self.spectrum refresh];
}

/// Both layouts expose a stable intrinsic height to the surrounding stack.
+ (CGFloat)expandedHeight { return LWBaseHeight + LWStatusHeight; }

- (CGSize)intrinsicContentSize {
    BOOL status = !self.message.hidden || !self.spectrum.hidden;
    return CGSizeMake(UIViewNoIntrinsicMetric, self.expand ? LWCompactHeight : LWBaseHeight + (status ? LWStatusHeight : 0));
}

/// Recompute hit frames from the actual host width, including compact screens.
- (void)layoutSubviews {
    [super layoutSubviews];
    if (self.expand) [self layoutCompact];
    else [self layoutFull];
    self.spinner.center = self.primary.center;
}

/// In the error state the cover still opens details of playback, while the two text lines share a retry target.
- (void)layoutCompact {
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    CGFloat trailing = width - LWCompactInset;
    BOOL failed = self.player.status == LWPlayerStatusEnded;
    self.layer.cornerRadius = height / 2;
    self.stopButton.frame = CGRectMake(trailing - (failed ? 1 : 2) * LWCompactSlot, 0, LWCompactSlot, height);
    CGFloat end = CGRectGetMinX(self.stopButton.frame);
    self.spectrum.frame = CGRectMake(end - LWCompactMeter - LWCompactInset, 0, LWCompactMeter, height);
    CGFloat titleStart = LWCompactCover + 2 * LWCompactInset;
    self.open.frame = CGRectMake(0, 0, failed ? titleStart : self.spectrum.hidden ? end : CGRectGetMinX(self.spectrum.frame), height);
    self.art.frame = CGRectMake(LWCompactInset, (height - LWCompactCover) / 2, LWCompactCover, LWCompactCover);
    self.title.frame = CGRectMake(titleStart, 0, MAX(0, self.open.bounds.size.width - titleStart), height);
    self.message.frame = CGRectMake(titleStart, 0, end - titleStart, height / 2);
    self.primary.frame = failed ? CGRectMake(titleStart, 0, end - titleStart, height) : CGRectMake(trailing - LWCompactSlot, 0, LWCompactSlot, height);
    self.primary.contentVerticalAlignment = failed ? UIControlContentVerticalAlignmentBottom : UIControlContentVerticalAlignmentCenter;
    self.message.adjustsFontSizeToFitWidth = YES;
    self.message.minimumScaleFactor = 0.8;
}

/// The clock, transports and volume stay anchored to the bottom as the analyzer collapses.
- (void)layoutFull {
    CGFloat width = self.bounds.size.width;
    CGFloat height = self.bounds.size.height;
    CGFloat center = width / 2;
    CGFloat row = height - LWTransportBottom;
    CGFloat scale = MIN(1, (center - LWTouch / 2) / LWRepairOffset);
    BOOL failed = self.player.status == LWPlayerStatusEnded;
    self.layer.cornerRadius = LWPanelRadius;
    self.spectrum.frame = CGRectMake(LWMeterInset, LWMeterTop, width - 2 * LWMeterInset, LWStatusHeight - LWMeterTop);
    self.message.frame = CGRectMake(LWVolumeInset, LWMeterTop, width - 2 * LWVolumeInset, LWStatusHeight - LWMeterTop);
    self.clock.frame = CGRectMake(0, height - LWClockBottom - LWTouch / 2, width, LWTouch);
    self.repair.frame = CGRectMake(center - LWRepairOffset * scale - LWTouch / 2, row - LWTouch / 2, LWTouch, LWTouch);
    self.stopButton.frame = CGRectMake(center - LWStopOffset * scale - LWTouch / 2, row - LWTouch / 2, LWTouch, LWTouch);
    /// The thumb mirrors Exterminate and stays reachable during an interruption.
    self.favoriteButton.frame = CGRectMake(center + LWRepairOffset * scale - LWTouch / 2, row - LWTouch / 2, LWTouch, LWTouch);
    CGFloat end = self.favoriteButton ? CGRectGetMinX(self.favoriteButton.frame) : width - LWVolumeInset;
    CGFloat start = CGRectGetMaxX(self.stopButton.frame);
    self.primary.frame = failed ? CGRectMake(start, row - LWPrimary / 2, MAX(0, end - start), LWPrimary)
                                : CGRectMake(center - LWPrimary / 2, row - LWPrimary / 2, LWPrimary, LWPrimary);
    self.volume.frame = CGRectMake(LWVolumeInset, height - LWSliderBottom - LWTouch / 2, width - 2 * LWVolumeInset, LWTouch);
}
@end
