#import "LWPlayerSpectrum.h"
#import "LWLivePlayer.h"
#import "LWSpectrumLevels.h"
#import "LWCatalogViewController.h"

/// The two reference displays show ten and sixteen groups from the same 64 bands.
static const NSUInteger LWCompactBands = 10;
/// Mockup 05 leaves a quarter of each full slot clear between bars.
static const NSUInteger LWFullBands = 16;
/// Bar width as a share of the allocated slot.
static const CGFloat LWBarShare = 0.74;
/// A quarter-width radius leaves half the end flat even on the shortest bar.
static const CGFloat LWCornerShare = 0.25;
/// Peak marks use the stronger foreground, as in the Mac player.
static const CGFloat LWBarAlpha = 0.7;
/// A silent frame still has a visible baseline.
static const CGFloat LWMinimumBar = 2;
/// The small meter fits within the standard touch area.
static const CGFloat LWCompactHeight = 18;
/// Floor marks need visible separation from their bars.
static const CGFloat LWPeakGap = 2;

/// Each surface holds its own grouping and subscription. No sample is synthesized for a waiting player.
@interface LWPlayerSpectrum ()
/// Both meters share a single tap through this session.
@property (nonatomic, strong) LWLivePlayer *player;
/// Present only while this meter needs frames.
@property (nonatomic, strong) id token;
/// Local peak history is cleared whenever the meter disappears.
@property (nonatomic, strong) LWSpectrumLevels *levels;
/// Latest grouped frame, empty while detached.
@property (nonatomic, copy) NSArray<NSNumber *> *bands;
/// Fixed by the container at creation.
@property (nonatomic) BOOL compact;
/// Last rendered style for transitions and VoiceOver.
@property (nonatomic) LWSpectrumStyle style;
@end

@implementation LWPlayerSpectrum

- (instancetype)initWithPlayer:(LWLivePlayer *)player compact:(BOOL)compact {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _player = player;
    _compact = compact;
    _levels = LWSpectrumLevels.new;
    _bands = @[];
    self.opaque = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = NSLocalizedStringFromTable(@"Change Analyzer Style", @"Playback", @"Spectrum button");
    [self addTarget:self action:@selector(changeStyle) forControlEvents:UIControlEventTouchUpInside];
    [self refresh];
    return self;
}

- (void)dealloc {
    if (_token) [_player removeSpectrumWatcher:_token];
}

/// UIKit removes detached surfaces from the audio demand immediately.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self refresh];
}

/// Activate the same switch for assistive input and a direct tap.
- (BOOL)accessibilityActivate {
    [self changeStyle];
    return YES;
}

/// This preference survives switching between layouts and restarting the app.
- (void)changeStyle {
    self.player.spectrumStyle = self.player.spectrumStyle == LWSpectrumStyleFromTheFloor
        ? LWSpectrumStyleFromTheMiddle : LWSpectrumStyleFromTheFloor;
}

- (void)refresh {
    /// A disabled analyzer has no tap demand, including while its parent is hidden.
    self.hidden = !self.player.showsSpectrumAnalyzer || self.player.status != LWPlayerStatusPlaying;
    if (self.style != self.player.spectrumStyle) LWCrossfade(self);
    self.style = self.player.spectrumStyle;
    self.accessibilityValue = self.style == LWSpectrumStyleFromTheMiddle
        ? NSLocalizedStringFromTable(@"From the Middle", @"Playback", @"Spectrum style")
        : NSLocalizedStringFromTable(@"From the Bottom", @"Playback", @"Spectrum style");
    if (self.hidden || !self.window || self.superview.hidden) {
        if (self.token) [self.player removeSpectrumWatcher:self.token];
        self.token = nil;
        self.bands = @[];
        [self.levels updateWithBands:self.bands atTime:0];
    } else if (!self.token) {
        /// The session retains subscriptions until removal, so a watcher must not retain its view.
        __weak typeof(self) weakSelf = self;
        self.token = [self.player addSpectrumWatcher:^(NSArray<NSNumber *> *samples) {
            [weakSelf displaySamples:samples];
        }];
    }
    [self setNeedsDisplay];
}

/// Group before computing peaks so narrow displays keep the loudest frequency in each slot.
- (void)displaySamples:(NSArray<NSNumber *> *)samples {
    self.bands = [LWSpectrumLevels bands:samples groupedInto:self.compact ? LWCompactBands : LWFullBands];
    [self.levels updateWithBands:self.bands atTime:CACurrentMediaTime()];
    [self setNeedsDisplay];
}

/// Centered bars grow in both directions. Only the floor style has falling marks.
- (void)drawRect:(CGRect)dirtyRect {
    if (!self.bands.count) return;
    /// Hit area and visible level height are independent in the compact layout.
    CGFloat height = self.compact ? MIN(LWCompactHeight, self.bounds.size.height) : self.bounds.size.height;
    CGFloat bottom = CGRectGetMidY(self.bounds) + height / 2;
    CGFloat slot = self.bounds.size.width / self.bands.count;
    CGFloat width = slot * LWBarShare;
    BOOL middle = self.style == LWSpectrumStyleFromTheMiddle;
    for (NSUInteger index = 0; index < self.bands.count; index++) {
        /// Each group stands in the center of its slot, including the first and last.
        CGFloat left = index * slot + (slot - width) / 2;
        CGFloat length = MIN(height, MAX(LWMinimumBar, self.bands[index].doubleValue * height));
        CGFloat top = middle ? CGRectGetMidY(self.bounds) - length / 2 : bottom - length;
        [[self.tintColor colorWithAlphaComponent:middle ? 1 : LWBarAlpha] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(left, top, width, length)
                                    cornerRadius:MIN(width, length) * LWCornerShare] fill];
        if (middle) continue;
        /// Keep the entire mark inside the meter even at maximum amplitude.
        CGFloat mark = self.compact ? 1 : LWMinimumBar;
        CGFloat peak = MAX(bottom - height, bottom - self.levels.peaks[index].doubleValue * height - mark);
        if (peak + mark + LWPeakGap > top) continue;
        [self.tintColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(left, peak, width, mark) cornerRadius:mark / 2] fill];
    }
}
@end
