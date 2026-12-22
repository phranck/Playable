#import "LWPlayerSpectrum.h"
#import "LWLivePlayer.h"
#import "LWSpectrumLevels.h"
#import "LWCatalogViewController.h"
#import <math.h>
#import <string.h>

/// The mini player groups four or five adjacent FFT bands per bar.
static const NSUInteger LWCompactBands = 14;
/// The full player shows one FFT band or two adjacent bands per bar.
enum { LWFullBands = 34 };
/// Each gap spans `3.9%` of the mini analyzer width.
static const CGFloat LWCompactBarShare = 0.454;
/// Each gap spans `1.625%` of the full analyzer width.
static const CGFloat LWFullBarShare = 0.4475;
/// Reach a transient in about two frames at `60 Hz`, regardless of intervening samples.
static const NSTimeInterval LWBarRiseDuration = 0.032;
/// Show a quarter of the rise immediately so the first window produces visible motion.
static const CGFloat LWInitialRise = 0.25;
/// Each time constant leaves about `37%` of the distance to the latest reading.
static const NSTimeInterval LWBarReleaseTime = 0.04;
/// Snap subpixel differences to the target so silence can stop the display link.
static const CGFloat LWBarTolerance = 0.001;
/// Extend both ends of a centered bar without changing the measured level or peak history.
static const CGFloat LWCenterScale = 1.2;
/// Allow a sustained tone to span the nominal `100 ms` tap interval plus scheduling jitter.
static const NSTimeInterval LWReadingLifetime = 0.15;
/// A quarter-width radius leaves half the end flat even on the shortest bar.
static const CGFloat LWCornerShare = 0.25;
/// Peak marks use the stronger foreground, as in the Mac player.
static const CGFloat LWBarAlpha = 0.7;
/// Both ends of the centered gradient reach half opacity at full excursion.
static const CGFloat LWCenteredOuterAlpha = 0.5;
/// A silent frame still has a visible baseline.
static const CGFloat LWMinimumBar = 2;
/// Loud centered bars use over half the capsule. The rest stays a touch area.
static const CGFloat LWCompactCenteredHeight = 34;
/// Bars from the bottom rise in one direction only and look taller at the same height.
static const CGFloat LWCompactFloorHeight = 26;
/// Floor marks need visible separation from their bars.
static const CGFloat LWPeakGap = 2;

/// Each group retains its own transient while subsequent windows update the release target.
typedef struct {
    /// Latest normalized reading, initially silent and zero again after expiration.
    CGFloat target;
    /// Visible level at the start of the rise, initially zero.
    CGFloat origin;
    /// Highest normalized reading during this rise, initially zero.
    CGFloat peak;
    /// Fixed completion time in seconds. Zero means no peak awaits display.
    NSTimeInterval deadline;
} LWBarMotion;

/// Each surface holds its own grouping and subscription. No sample is synthesized for a waiting player.
@interface LWPlayerSpectrum ()
/// Both meters share a single tap through this session.
@property (nonatomic, strong) LWLivePlayer *player;
/// Present only while this meter needs frames.
@property (nonatomic, strong) id token;
/// Local peak history is cleared whenever the meter disappears.
@property (nonatomic, strong) LWSpectrumLevels *levels;
/// Normalized bar heights retain short peaks across windows. Empty until the first reading.
@property (nonatomic, strong) NSMutableArray<NSNumber *> *bands;
/// Arrival time in seconds on the Core Animation clock. Zero before the first window.
@property (nonatomic) NSTimeInterval lastSampleTime;
/// Last envelope update in seconds. Zero after a subscription ends.
@property (nonatomic) NSTimeInterval lastUpdateTime;
/// Only a subscribed meter can request frames. Initially `nil`.
@property (nonatomic, strong) UIUpdateLink *updateLink;
/// A scene entering the background suspends demand until it becomes active again.
@property (nonatomic) BOOL background;
/// Fixed by the container at creation.
@property (nonatomic) BOOL compact;
/// Last rendered style for transitions and VoiceOver.
@property (nonatomic) LWSpectrumStyle style;
@end

@implementation LWPlayerSpectrum {
    /// The full layout bounds the number of groups. A fresh subscription starts at silence.
    LWBarMotion _motion[LWFullBands];
}

- (instancetype)initWithPlayer:(LWLivePlayer *)player compact:(BOOL)compact {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    _player = player;
    _compact = compact;
    _levels = LWSpectrumLevels.new;
    _bands = NSMutableArray.new;
    /// A scene can leave the foreground without detaching its player views.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(sceneChanged:) name:UISceneDidEnterBackgroundNotification object:nil];
    [center addObserver:self selector:@selector(sceneChanged:) name:UISceneDidActivateNotification object:nil];
    self.opaque = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    self.accessibilityLabel = NSLocalizedStringFromTable(@"Change Analyzer Style", @"Playback", @"Spectrum button");
    [self addTarget:self action:@selector(changeStyle) forControlEvents:UIControlEventTouchUpInside];
    [self refresh];
    return self;
}

- (void)dealloc {
    _updateLink.enabled = NO;
    if (_token) [_player removeSpectrumWatcher:_token];
}

/// A stationary meter must redraw in the new panel color even before another audio window arrives.
- (void)tintColorDidChange {
    [super tintColorDidChange];
    [self setNeedsDisplay];
}

/// UIKit removes detached surfaces from the audio demand immediately.
- (void)didMoveToWindow {
    [super didMoveToWindow];
    self.background = self.window.windowScene.activationState == UISceneActivationStateBackground;
    [self refresh];
}

/**
 Stops both analysis and drawing while this scene is offscreen.
 @param note Background or activation notification from a window scene.
 */
- (void)sceneChanged:(NSNotification *)note {
    if (note.object != self.window.windowScene) return;
    self.background = [note.name isEqual:UISceneDidEnterBackgroundNotification];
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
    if (self.style != self.player.spectrumStyle) {
        LWCrossfade(self);
        self.style = self.player.spectrumStyle;
        /// The center style has no marks. Switching back starts from the current bars.
        [self.levels updateWithBands:@[] atTime:0];
        if (self.style != LWSpectrumStyleFromTheMiddle) [self.levels updateWithBands:self.bands atTime:self.lastUpdateTime];
    }
    self.accessibilityValue = self.style == LWSpectrumStyleFromTheMiddle
        ? NSLocalizedStringFromTable(@"From the Middle", @"Playback", @"Spectrum style")
        : NSLocalizedStringFromTable(@"From the Bottom", @"Playback", @"Spectrum style");
    if (self.hidden || !self.window || self.superview.hidden || self.background) {
        self.updateLink.enabled = NO;
        self.updateLink = nil;
        if (self.token) [self.player removeSpectrumWatcher:self.token];
        self.token = nil;
        memset(_motion, 0, sizeof(_motion));
        self.lastSampleTime = self.lastUpdateTime = 0;
        [self.bands removeAllObjects];
        [self.levels updateWithBands:self.bands atTime:0];
    } else if (!self.token) {
        /// Neither the session nor the view's update link owns the meter through its callback.
        __weak typeof(self) weakSelf = self;
        self.updateLink = [UIUpdateLink updateLinkForView:self actionHandler:^(UIUpdateLink *link, UIUpdateInfo *info) {
            if (weakSelf.updateLink == link) [weakSelf updateWithSamples:nil atTime:CACurrentMediaTime()];
        }];
        self.updateLink.enabled = NO;
        self.updateLink.requiresContinuousUpdates = YES;
        self.token = [self.player addSpectrumWatcher:^(NSArray<NSNumber *> *samples) {
            [weakSelf updateWithSamples:samples atTime:CACurrentMediaTime()];
        }];
    }
    [self setNeedsDisplay];
}

/**
 Advances one bar to the delivery time before accepting a new release target.
 @param motion Persistent state for this group. Only a display tick consumes a pending peak.
 @param level Previously visible level between silence and full scale.
 @param sample New normalized reading, or `nil` on a display tick.
 @param now Monotonic time in seconds.
 @param retention Fraction of the distance remaining while the previous reading was valid.
 @param fade Fraction of the level remaining after expiration, or `1` for a fresh reading.
 @returns The normalized level to draw and pass to the peak marks.
 */
static CGFloat LWAdvanceBar(LWBarMotion *motion, CGFloat level, NSNumber *sample, NSTimeInterval now, CGFloat retention, CGFloat fade) {
    if (!motion->deadline) level = motion->target + (level - motion->target) * retention;
    if (fade < 1) {
        /// A missed display interval must not revive an expired peak on the next delivery.
        level = (motion->deadline ? motion->peak : level) * fade;
        motion->deadline = 0;
        motion->target = 0;
    }
    if (fabs(level - motion->target) < LWBarTolerance) level = motion->target;
    if (sample) {
        motion->target = sample.doubleValue;
        if (motion->deadline) {
            motion->peak = MAX(motion->peak, motion->target);
        } else if (motion->target > level) {
            motion->origin = level;
            motion->peak = motion->target;
            motion->deadline = now + LWBarRiseDuration;
        }
    }
    if (!motion->deadline) return level;
    if (now >= motion->deadline) {
        if (!sample) motion->deadline = 0;
        return motion->peak;
    }
    /// A stronger window can raise the destination without restarting the clock.
    CGFloat remaining = (motion->deadline - now) / LWBarRiseDuration;
    return motion->peak - (motion->peak - motion->origin) * (1 - LWInitialRise) * remaining;
}

/**
 Animates each grouped reading and releases it toward the latest level between tap deliveries.
 @param samples Normalized FFT bands in frequency order, or `nil` for a display update without new audio.
 @param now Monotonic seconds from the same clock for audio delivery and display updates.
 */
- (void)updateWithSamples:(NSArray<NSNumber *> *)samples atTime:(NSTimeInterval)now {
    if (!self.token || now < self.lastUpdateTime) return;
    /// A steady or silent input needs no repeated drawing while waiting for the next window.
    NSArray<NSNumber *> *readings = samples ? [LWSpectrumLevels bands:samples groupedInto:self.compact ? LWCompactBands : LWFullBands] : nil;
    BOOL changed = readings && self.bands.count != readings.count;
    if (changed) {
        /// A different grouping has no corresponding motion or visible heights.
        memset(_motion, 0, sizeof(_motion));
        [self.bands removeAllObjects];
        while (self.bands.count < readings.count) [self.bands addObject:@0];
    }
    /// Split the elapsed time at expiration so a delayed frame decays toward silence only after that boundary.
    NSTimeInterval expiry = self.lastSampleTime + LWReadingLifetime;
    CGFloat retention = exp(-MAX(0, MIN(now, expiry) - self.lastUpdateTime) / LWBarReleaseTime);
    CGFloat fade = exp(-MAX(0, now - MAX(expiry, self.lastUpdateTime)) / LWBarReleaseTime);
    if (samples) self.lastSampleTime = now;
    self.lastUpdateTime = now;
    /// Once every bar and visible mark reaches silence, only fresh samples can restart the link.
    BOOL moving = NO;
    for (NSUInteger index = 0; index < self.bands.count; index++) {
        CGFloat previous = self.bands[index].doubleValue;
        CGFloat level = LWAdvanceBar(&_motion[index], previous, readings[index], now, retention, fade);
        if (level != previous) {
            self.bands[index] = @(level);
            changed = YES;
        }
        moving = moving || level > 0;
    }
    if (self.style != LWSpectrumStyleFromTheMiddle) {
        /// A falling mark can be the only moving part, including on its final frame.
        for (NSUInteger index = 0; !changed && index < self.bands.count; index++) {
            changed = self.levels.peaks[index].doubleValue > self.bands[index].doubleValue;
        }
        [self.levels updateWithBands:self.bands atTime:now];
        for (NSNumber *peak in self.levels.peaks) moving = moving || peak.doubleValue > 0;
    }
    if (self.updateLink.enabled != moving) self.updateLink.enabled = moving;
    if (changed) [self setNeedsDisplay];
}

/**
 Centers each painted column within its slot independently of the touch area.
 @param index Zero-based group in the current nonempty frame.
 @returns The full-height column shared by the bar and its peak mark, in points.
 */
- (CGRect)columnAtIndex:(NSUInteger)index {
    /// The compact player reserves extra height for taps above and below the bars.
    CGFloat compactHeight = self.style == LWSpectrumStyleFromTheMiddle ? LWCompactCenteredHeight : LWCompactFloorHeight;
    CGFloat height = self.compact ? MIN(compactHeight, self.bounds.size.height) : self.bounds.size.height;
    /// Equal slots leave half a gap at each outer edge.
    CGFloat slot = self.bounds.size.width / self.bands.count;
    CGFloat width = slot * (self.compact ? LWCompactBarShare : LWFullBarShare);
    CGFloat left = index * slot + (slot - width) / 2;
    return CGRectMake(left, CGRectGetMidY(self.bounds) - height / 2, width, height);
}

/**
 Scales the visible excursion before applying the silent baseline and the column limit.
 @param level Normalized bar level after release, from `0` to `1`.
 @param column Full drawing area for one frequency group, excluding touch padding.
 @returns A centered or bottom-aligned bar within the column, in points.
 */
- (CGRect)barRectForLevel:(CGFloat)level inColumn:(CGRect)column {
    /// Both ends of a centered bar move by the same distance from the midpoint.
    BOOL middle = self.style == LWSpectrumStyleFromTheMiddle;
    CGFloat height = CGRectGetHeight(column);
    CGFloat length = MIN(height, MAX(LWMinimumBar, level * height * (middle ? LWCenterScale : 1)));
    CGFloat top = middle ? CGRectGetMidY(column) - length / 2 : CGRectGetMaxY(column) - length;
    return CGRectMake(column.origin.x, top, column.size.width, length);
}

/**
 Paints centered bars or bottom-aligned bars with independent falling marks.
 @param dirtyRect Invalidated region in the control's coordinate system.
 */
- (void)drawRect:(CGRect)dirtyRect {
    if (!self.bands.count || CGRectIsEmpty(self.bounds)) return;
    /// All centered bars share one clip so their heights only reveal more of the gradient.
    UIBezierPath *centeredBars = self.style == LWSpectrumStyleFromTheMiddle ? UIBezierPath.bezierPath : nil;
    /// The current tint supplies the gradient endpoints or the uniform fill beneath peak marks.
    UIColor *barColor = [self.tintColor colorWithAlphaComponent:centeredBars ? LWCenteredOuterAlpha : LWBarAlpha];
    for (NSUInteger index = 0; index < self.bands.count; index++) {
        /// The bar and its mark share the same horizontal edges even at fractional widths.
        CGRect column = [self columnAtIndex:index];
        CGRect bar = [self barRectForLevel:self.bands[index].doubleValue inColumn:column];
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:bar cornerRadius:MIN(bar.size.width, bar.size.height) * LWCornerShare];
        if (centeredBars) {
            [centeredBars appendPath:path];
            continue;
        }
        [barColor setFill];
        [path fill];
        /// Keep the entire mark inside the meter even at maximum amplitude.
        CGFloat mark = self.compact ? 1 : LWMinimumBar;
        CGFloat peak = MAX(CGRectGetMinY(column), CGRectGetMaxY(column) - self.levels.peaks[index].doubleValue * CGRectGetHeight(column) - mark);
        if (peak + mark + LWPeakGap > CGRectGetMinY(bar)) continue;
        [self.tintColor setFill];
        [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(column.origin.x, peak, column.size.width, mark) cornerRadius:mark / 2] fill];
    }
    if (!centeredBars || centeredBars.empty) return;
    /// The full column excludes the mini player touch padding and stays fixed between frames.
    CGRect column = [self columnAtIndex:0];
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context || CGRectIsEmpty(column)) return;
    /// Three equally spaced stops mirror the linear fade around the opaque center.
    UIColor *center = [self.tintColor colorWithAlphaComponent:1];
    NSArray *colors = @[(__bridge id)barColor.CGColor, (__bridge id)center.CGColor, (__bridge id)barColor.CGColor];
    CGGradientRef gradient = CGGradientCreateWithColors(NULL, (__bridge CFArrayRef)colors, NULL);
    if (!gradient) return;
    CGContextSaveGState(context);
    [centeredBars addClip];
    CGContextDrawLinearGradient(context, gradient, CGPointMake(0, CGRectGetMinY(column)), CGPointMake(0, CGRectGetMaxY(column)), 0);
    CGContextRestoreGState(context);
    CGGradientRelease(gradient);
}
@end
