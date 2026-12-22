#import "LWPlayerPanel.h"
#import "LWLivePlayer.h"
#import "LWAirPlayDestination.h"
#import "LWPlayerSpectrum.h"
#import "LWSettingsPreferences.h"
#import "LWArtworkView.h"
#import "LWPodcastPresentation.h"
#import "LWCatalogViewController.h"
#import <limits.h>
#import <math.h>

/// Mockup 54 defines the capsule height.
static const CGFloat LWCompactHeight = 61;
/// Gap around the cover, equal to the one around the selected tab in the glass tab bar.
static const CGFloat LWCompactCoverInset = 4;
/// Cover edge that leaves this gap above, below and before the cover.
static const CGFloat LWCompactCover = LWCompactHeight - 2 * LWCompactCoverInset;
/// Gap between the cover and title, around the analyzer and after the last button.
static const CGFloat LWCompactInset = 10;
/// Mockup 01 reserves this width for the mini player analyzer.
static const CGFloat LWCompactMeter = 66;
/// Each trailing transport in the mini player gets an independent touch region.
static const CGFloat LWCompactSlot = 51;
/// Minimum square touch area for secondary buttons.
static const CGFloat LWTouch = 44;
/// Diameter and center spacing of the full controls in mockup 05.
static const CGFloat LWPrimary = 58;
/// Stop is one step to the left of the center. AirPlay mirrors it on the right.
static const CGFloat LWStopOffset = 69;
/// The thumb sits farther out on the same row.
static const CGFloat LWThumbOffset = 127;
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

/// The Mac's `NSImage+Podlive` limits saturation so both muted and vivid covers retain a usable hue.
static const CGFloat LWMinimumSaturation = 0.35;
/// Fully saturated covers leave some room for lighter controls.
static const CGFloat LWMaximumSaturation = 0.85;
/// Near-black artwork still distinguishes the transport from the surrounding screen.
static const CGFloat LWMinimumBrightness = 0.32;
/// The brightest panel uses the same ceiling as the Mac player.
static const CGFloat LWMaximumBrightness = 0.58;
/// Start tinted controls at the brightness used by `LWPlayerTint.brightColor`.
static const CGFloat LWControlBrightness = 0.92;
/// The unfilled track in mockup 05 blends the control color into the panel.
static const CGFloat LWTrackOpacity = 0.3;

/**
 Samples the same decoded sRGB pixel as the Mac without fetching or retaining a second cover.
 @param image Accepted artwork, a placeholder symbol, or `nil` after clearing the binding.
 @returns The bounded panel color, or `nil` for a placeholder or empty image.
 */
static UIColor *LWCoverColor(UIImage *image) {
    if (image.isSymbolImage || !image.CGImage) return nil;
    /// A single premultiplied pixel preserves the Mac's channel order and transparency handling.
    struct { uint8_t red, green, blue, alpha; } pixel = {0};
    /// Convert wide gamut images before comparing the three components.
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    /// Big endian storage keeps the alpha byte last on every device.
    CGContextRef context = CGBitmapContextCreate(&pixel, 1, 1, CHAR_BIT, sizeof(pixel), space,
                                               kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, 1, 1), image.CGImage);
    CGContextRelease(context);
    if (!pixel.alpha) return nil;
    /// The sample spans one unsigned byte per component.
    const CGFloat maximum = UINT8_MAX;
    /// The hue survives both clamps, even when the average is much darker than the panel.
    UIColor *average = [UIColor colorWithRed:pixel.red / maximum green:pixel.green / maximum blue:pixel.blue / maximum alpha:1];
    /// Each component is normalized to the unit interval.
    CGFloat hue = 0, saturation = 0, brightness = 0;
    if (![average getHue:&hue saturation:&saturation brightness:&brightness alpha:NULL]) return nil;
    return [UIColor colorWithHue:hue saturation:MIN(MAX(saturation, LWMinimumSaturation), LWMaximumSaturation)
                     brightness:MIN(MAX(brightness, LWMinimumBrightness), LWMaximumBrightness) alpha:1];
}

/**
 Finds the main colors of a cover for the background of the full player.
 @param image Accepted artwork, a placeholder symbol, or `nil` after clearing the binding.
 @returns Up to four clearly different colors with the most common first, or `nil` for a placeholder or empty image.
 */
static NSArray<UIColor *> *LWCoverPalette(UIImage *image) {
    if (image.isSymbolImage || !image.CGImage) return nil;
    /// A small copy is enough to weigh the colors. Each component falls into one of four ranges.
    enum { side = 24, ranges = 4, groups = ranges * ranges * ranges, limit = 4 };
    struct { uint8_t red, green, blue, alpha; } pixels[side * side] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, side, side, CHAR_BIT, side * sizeof(pixels[0]), space,
                                               kCGBitmapByteOrder32Big | (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (!context) return nil;
    CGContextDrawImage(context, CGRectMake(0, 0, side, side), image.CGImage);
    CGContextRelease(context);
    /// Sums of the components and the number of pixels in each group.
    double sums[groups][3] = {{0}}, counts[groups] = {0};
    for (NSUInteger index = 0; index < side * side; index++) {
        /// Transparent margins are not part of the cover.
        if (pixels[index].alpha < UINT8_MAX / 2) continue;
        const NSUInteger width = (UINT8_MAX + 1) / ranges;
        NSUInteger group = (pixels[index].red / width * ranges + pixels[index].green / width) * ranges + pixels[index].blue / width;
        sums[group][0] += pixels[index].red;
        sums[group][1] += pixels[index].green;
        sums[group][2] += pixels[index].blue;
        counts[group]++;
    }
    /// Fewer pixels than this share are lettering or noise. Vivid colors count more than gray ones.
    const double minimumShare = 0.02, grayWeight = 0.25, minimumDistance = 0.18;
    double weights[groups] = {0};
    for (NSUInteger group = 0; group < groups; group++) {
        if (counts[group] < minimumShare * (double)(side * side)) continue;
        for (NSUInteger part = 0; part < 3; part++) sums[group][part] /= counts[group] * UINT8_MAX;
        double *color = sums[group];
        double chroma = MAX(color[0], MAX(color[1], color[2])) - MIN(color[0], MIN(color[1], color[2]));
        weights[group] = counts[group] * (grayWeight + chroma);
    }
    NSMutableArray<UIColor *> *palette = NSMutableArray.array;
    while (palette.count < limit) {
        NSUInteger best = 0;
        for (NSUInteger group = 1; group < groups; group++) if (weights[group] > weights[best]) best = group;
        if (weights[best] <= 0) break;
        /// Neighbors of a chosen color would only repeat it.
        for (NSUInteger group = 0; group < groups; group++) {
            double red = sums[group][0] - sums[best][0], green = sums[group][1] - sums[best][1], blue = sums[group][2] - sums[best][2];
            if (group != best && sqrt(red * red + green * green + blue * blue) < minimumDistance) weights[group] = 0;
        }
        weights[best] = 0;
        CGFloat hue = 0, saturation = 0, brightness = 0;
        UIColor *color = [UIColor colorWithRed:sums[best][0] green:sums[best][1] blue:sums[best][2] alpha:1];
        [color getHue:&hue saturation:&saturation brightness:&brightness alpha:NULL];
        /// The panel's brightness limits keep the text above the clouds legible.
        [palette addObject:[UIColor colorWithHue:hue saturation:saturation
                                      brightness:MIN(MAX(brightness, LWMinimumBrightness), LWMaximumBrightness) alpha:1]];
    }
    return palette.count ? palette : nil;
}

/**
 Converts a component to linear light for the WCAG relative luminance calculation.
 @param component Encoded sRGB intensity from zero to one.
 @returns Linear intensity in the same interval.
 */
static CGFloat LWLinearIntensity(CGFloat component) {
    /// The sRGB transfer function has a linear segment near black and a power curve above it.
    const CGFloat cutoff = 0.04045, slope = 12.92, offset = 0.055, exponent = 2.4;
    return component <= cutoff ? component / slope : pow((component + offset) / (1 + offset), exponent);
}

/**
 Includes the WCAG flare term so the ratio of two results gives their contrast directly.
 @param color Resolved opaque background or control color.
 @returns Relative luminance plus the flare term.
 */
static CGFloat LWContrastLevel(UIColor *color) {
    /// The sRGB luminance weights sum to one before the flare term is added.
    const CGFloat redWeight = 0.2126, greenWeight = 0.7152, blueWeight = 0.0722, flare = 0.05;
    /// System and cover colors both use normalized components.
    CGFloat red = 0, green = 0, blue = 0;
    [color getRed:&red green:&green blue:&blue alpha:NULL];
    return redWeight * LWLinearIntensity(red) + greenWeight * LWLinearIntensity(green) + blueWeight * LWLinearIntensity(blue) + flare;
}

/**
 Keeps the cover hue as far as the clock and retry label's contrast allows.
 @param background Resolved cover or system color.
 @param tinted Only dynamic artwork can color the controls, as in `LWPlayerTint`.
 @param high Increase Contrast requests stronger separation than the default text minimum.
 @returns Opaque ink shared by text, controls and analyzer marks.
 */
static UIColor *LWControlColor(UIColor *background, BOOL tinted, BOOL high) {
    /// WCAG contrast ratios for normal text and enhanced contrast.
    const CGFloat minimum = 4.5, enhanced = 7;
    /// Choose the more legible endpoint even if neither can reach enhanced contrast.
    CGFloat level = LWContrastLevel(background);
    BOOL light = LWContrastLevel(UIColor.whiteColor) / level >= level / LWContrastLevel(UIColor.blackColor);
    /// The initial candidate follows the Mac's lifted hue and saturation.
    CGFloat hue = 0, saturation = 0;
    if (tinted && [background getHue:&hue saturation:&saturation brightness:NULL alpha:NULL]) {
        /// Gradually blend toward the legible endpoint, leaving the panel color unchanged.
        const NSUInteger steps = 32;
        for (NSUInteger index = 0; index < steps; index++) {
            /// A zero blend starts with the original tint. A full blend gives black or white.
            CGFloat blend = (CGFloat)index / steps;
            CGFloat brightness = LWControlBrightness + blend * ((light ? 1 : 0) - LWControlBrightness);
            UIColor *ink = [UIColor colorWithHue:hue saturation:light ? saturation * (1 - blend) : saturation brightness:brightness alpha:1];
            CGFloat candidate = LWContrastLevel(ink);
            if ((light ? candidate / level : level / candidate) >= (high ? enhanced : minimum)) return ink;
        }
    }
    return light ? UIColor.whiteColor : UIColor.blackColor;
}

/// The mini player owns one full-resolution binding through expansion and collapse.
@interface LWPlayerArtwork : LWArtworkView
/// The latest full screen presentation can disappear while a request is pending.
@property (nonatomic, weak) UIImageView *mirror;
/// Only accepted images reach this callback. A placeholder clears the previous colors immediately.
@property (nonatomic, copy) void (^colorChanged)(UIColor *color, NSArray<UIColor *> *palette);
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
    if (self.colorChanged) self.colorChanged(LWCoverColor(image), LWCoverPalette(image));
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
/// The active presentation shares the compact panel's sample without retaining it after dismissal.
@property (nonatomic, weak) LWPlayerPanel *fullPanel;
/// The latest real cover remains available across preference changes. Initially `nil`.
@property (nonatomic, strong) UIColor *coverColor;
/// Main colors of the same cover for the background of the full player.
@property (nonatomic, copy) NSArray<UIColor *> *coverPalette;
/// Reads the same domain as the settings sheet and analyzer switch.
@property (nonatomic, strong) LWSettingsPreferences *preferences;
/// Cover, system or neutral color chosen in Settings. Glass receives it as a tint.
@property (nonatomic, strong) UIColor *surfaceColor;
/// Backs the mini player from iOS 26 on, absent in the full layout and on earlier systems.
@property (nonatomic, strong) UIVisualEffectView *glass;
/// Original ink before UIKit dims inactive controls during a modal presentation.
@property (nonatomic, strong) UIColor *foreground;
/// The full controller supplies this action when a favorites selection is available.
@property (nonatomic, strong) UIButton *favoriteButton;
/// Exists only while a presenter handles `showOutputs`.
@property (nonatomic, strong) UIButton *outputs;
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
/// Local gain, or the group's level while AirPlay speakers play.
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
    _preferences = [[LWSettingsPreferences alloc] initWithDefaults:player.defaults];
    self.layer.cornerCurve = kCACornerCurveContinuous;
    if (@available(iOS 26.0, *)) {
        if (expand) {
            _glass = UIVisualEffectView.new;
            _glass.cornerConfiguration = UICornerConfiguration.capsuleConfiguration;
            _glass.userInteractionEnabled = NO;
            [self addSubview:_glass];
        }
    }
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
    [center addObserver:self selector:@selector(appearanceChanged:) name:LWSettingsAppearanceDidChangeNotification object:player.defaults];
    [self registerForTraitChanges:UITraitCollection.systemTraitsAffectingColorAppearance withAction:@selector(updateColors)];
    [self updateColors];
    [center addObserver:self selector:@selector(refresh:) name:LWPlaybackDidChangeNotification object:player];
    if (!expand) {
        [center addObserver:self selector:@selector(updateClock:) name:LWPlaybackClockNotification object:player];
        [center addObserver:self selector:@selector(updateOutput) name:LWAirPlayDestinationDidChangeNotification object:player.airPlay];
    }
    [self refresh:nil];
    return self;
}

/**
 Applies appearance changes without publishing transport state or disturbing active subscriptions.
 @param note Main-thread publication from the settings sheet for this player.
 */
- (void)appearanceChanged:(NSNotification *)note {
    [self updateColors];
}

/**
 Keeps the sample even when the listener selects a different background source.
 @param coverColor Current artwork color, or `nil` until the binding accepts an image.
 */
- (void)setCoverColor:(UIColor *)coverColor {
    if (_coverColor == coverColor || [_coverColor isEqual:coverColor]) return;
    _coverColor = coverColor;
    if (self.preferences.playerColor == LWSettingsPlayerColorDynamic) [self updateColors];
}

/// Two covers can share an average but not their colors, so the background follows separately.
- (void)setCoverPalette:(NSArray<UIColor *> *)coverPalette {
    _coverPalette = [coverPalette copy];
    [self updateBackground];
}

/// The listener's color choice also decides whether the full background shows the cover.
- (void)updateBackground {
    if (!self.dynamicBackgroundChanged) return;
    self.dynamicBackgroundChanged(self.preferences.playerColor == LWSettingsPlayerColorDynamic ? self.coverPalette : nil);
}

/**
 Colors the mini player's glass or fills an opaque panel.
 @param surfaceColor Color that also decides the contrast of all controls.
 */
- (void)setSurfaceColor:(UIColor *)surfaceColor {
    _surfaceColor = surfaceColor;
    if (!self.glass) {
        self.backgroundColor = surfaceColor;
        return;
    }
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        /// Neutral glass already adapts to Light and Dark without a tint.
        BOOL neutral = [surfaceColor isEqual:UIColor.secondarySystemGroupedBackgroundColor];
        effect.tintColor = neutral ? nil : surfaceColor;
        self.glass.effect = effect;
    }
}

/// The round transport reverses the two colors. Retry and compact controls use ordinary ink.
- (void)updatePrimaryColors {
    /// A failed stream offers a label in place of the large play symbol.
    BOOL circle = !self.expand && self.player.status != LWPlayerStatusEnded;
    self.primary.backgroundColor = circle ? self.foreground : UIColor.clearColor;
    self.primary.tintColor = circle ? self.surfaceColor : nil;
    self.primary.layer.cornerRadius = circle ? LWPrimary / 2 : 0;
    self.spinner.color = circle ? self.surfaceColor : self.foreground;
}

/// Both panels follow the system blue in the settings preview and the Mac's cover-only decoration rule.
- (void)updateColors {
    /// Missing artwork and a new installation both use the standard grouped surface.
    LWSettingsPlayerColor mode = self.preferences.playerColor;
    UIColor *background = mode == LWSettingsPlayerColorDynamic ? self.coverColor : nil;
    [self updateBackground];
    if (mode == LWSettingsPlayerColorSystem) background = UIColor.systemBlueColor;
    /// Resolve the accent for this view so its controls follow Light, Dark and Increase Contrast.
    UIColor *ink = UIColor.labelColor;
    if (background) {
        BOOL tinted = mode == LWSettingsPlayerColorDynamic && self.preferences.tintsPlayerDecorations;
        ink = LWControlColor([background resolvedColorWithTraitCollection:self.traitCollection], tinted,
                             self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh);
    } else {
        background = UIColor.secondarySystemGroupedBackgroundColor;
    }
    if ([self.surfaceColor isEqual:background] && [self.foreground isEqual:ink]) return;
    LWCrossfade(self);
    self.surfaceColor = background;
    self.foreground = ink;
    self.tintColor = ink;
    self.title.textColor = ink;
    self.clock.textColor = ink;
    self.message.textColor = ink;
    self.volume.minimumTrackTintColor = ink;
    self.volume.maximumTrackTintColor = [ink colorWithAlphaComponent:LWTrackOpacity];
    self.volume.thumbTintColor = ink;
    [self updatePrimaryColors];
}

/// Symbol-only controls inherit the panel foreground and get separate accessible names.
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
    /// The binding already rejects stale completions. Forward only its accepted image to both panels.
    __weak typeof(self) weakSelf = self;
    self.art.colorChanged = ^(UIColor *color, NSArray<UIColor *> *palette) {
        /// The compact panel owns the source throughout this synchronous publication.
        LWPlayerPanel *compact = weakSelf;
        compact.coverColor = color;
        compact.fullPanel.coverColor = color;
        compact.coverPalette = palette;
        compact.fullPanel.coverPalette = palette;
    };
    self.art.clipsToBounds = YES;
    /// The round cover follows the end of the capsule, as in the Mac player.
    self.art.layer.cornerRadius = LWCompactCover / 2;
    [self.open addSubview:self.art];
    [self.open addSubview:self.title];
    self.message.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
}

+ (CGFloat)coverEdge { return LWReferenceCover; }

- (void)mirrorArtworkIn:(UIImageView *)destination panel:(LWPlayerPanel *)panel {
    self.fullPanel = panel;
    panel.coverColor = self.coverColor;
    panel.coverPalette = self.coverPalette;
    self.art.mirror = destination;
    [self.art updateMirror];
}

/// The full controller installs the subscription action separately.
- (void)installFullControls {
    self.clock = [self label];
    self.clock.font = [UIFont monospacedDigitSystemFontOfSize:self.clock.font.pointSize weight:UIFontWeightSemibold];
    self.message.numberOfLines = 0;
    self.volume = UISlider.new;
    self.volume.minimumValueImage = [UIImage systemImageNamed:@"speaker.fill"];
    self.volume.maximumValueImage = [UIImage systemImageNamed:@"speaker.wave.3.fill"];
    self.volume.accessibilityLabel = NSLocalizedStringFromTable(@"Volume", @"Playback", @"Local output");
    [self.volume addTarget:self action:@selector(changeVolume) forControlEvents:UIControlEventValueChanged];
    [self.volume addTarget:self action:@selector(updateOutput) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [self addSubview:self.volume];
}

- (void)setShowOutputs:(dispatch_block_t)showOutputs {
    _showOutputs = [showOutputs copy];
    if (!showOutputs || self.outputs) return;
    self.outputs = [self button:@"airplay.audio" action:@selector(openOutputs)];
    [self.outputs setPreferredSymbolConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:26] forImageInState:UIControlStateNormal];
    self.outputs.accessibilityLabel = @"AirPlay";
    [self updateOutput];
    [self setNeedsLayout];
}

/// Choosing an output never opens another stream.
- (void)openOutputs { if (self.showOutputs) self.showOutputs(); }

/// VoiceOver names the speakers. The slider follows them because the local gain is inaudible meanwhile.
- (void)updateOutput {
    LWAirPlayDestination *airPlay = self.player.airPlay;
    NSArray<NSString *> *names = [airPlay.selected valueForKey:@"name"];
    self.outputs.accessibilityValue = names.count ? [NSListFormatter localizedStringByJoiningStrings:names] : nil;
    NSNumber *level = airPlay.isActive ? [airPlay volumeForIdentifier:nil] : @(self.player.localVolume);
    if (self.volume.enabled != (level != nil)) LWCrossfade(self.volume);
    self.volume.enabled = level != nil;
    if (!level || self.volume.tracking || (airPlay.isActive && [airPlay isAdjustingIdentifier:nil])) return;
    [self.volume setValue:level.floatValue animated:LWMotionForView(self) == LWViewMotionMove];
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
/// Either owner persists its own level, so the phone's setting survives time spent on speakers.
- (void)changeVolume {
    if (self.player.airPlay.isActive) [self.player.airPlay setVolume:self.volume.value forIdentifier:nil];
    else self.player.localVolume = self.volume.value;
}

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
    [self updatePrimaryColors];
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
        [self updateOutput];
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
    self.glass.frame = self.bounds;
    self.stopButton.frame = CGRectMake(trailing - (failed ? 1 : 2) * LWCompactSlot, 0, LWCompactSlot, height);
    CGFloat end = CGRectGetMinX(self.stopButton.frame);
    self.spectrum.frame = CGRectMake(end - LWCompactMeter - LWCompactInset, 0, LWCompactMeter, height);
    CGFloat titleStart = LWCompactCoverInset + LWCompactCover + LWCompactInset;
    self.open.frame = CGRectMake(0, 0, failed ? titleStart : self.spectrum.hidden ? end : CGRectGetMinX(self.spectrum.frame), height);
    self.art.frame = CGRectMake(LWCompactCoverInset, (height - LWCompactCover) / 2, LWCompactCover, LWCompactCover);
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
    CGFloat scale = MIN(1, (center - LWTouch / 2) / LWThumbOffset);
    BOOL failed = self.player.status == LWPlayerStatusEnded;
    self.layer.cornerRadius = LWPanelRadius;
    self.spectrum.frame = CGRectMake(LWMeterInset, LWMeterTop, width - 2 * LWMeterInset, LWStatusHeight - LWMeterTop);
    self.message.frame = CGRectMake(LWVolumeInset, LWMeterTop, width - 2 * LWVolumeInset, LWStatusHeight - LWMeterTop);
    self.clock.frame = CGRectMake(0, height - LWClockBottom - LWTouch / 2, width, LWTouch);
    self.stopButton.frame = CGRectMake(center - LWStopOffset * scale - LWTouch / 2, row - LWTouch / 2, LWTouch, LWTouch);
    /// The thumb stays reachable during an interruption.
    self.favoriteButton.frame = CGRectMake(center + LWThumbOffset * scale - LWTouch / 2, row - LWTouch / 2, LWTouch, LWTouch);
    self.outputs.frame = CGRectMake(center + LWStopOffset * scale - LWTouch / 2, row - LWTouch / 2, LWTouch, LWTouch);
    CGFloat end = self.outputs ? CGRectGetMinX(self.outputs.frame) : self.favoriteButton ? CGRectGetMinX(self.favoriteButton.frame) : width - LWVolumeInset;
    CGFloat start = CGRectGetMaxX(self.stopButton.frame);
    self.primary.frame = failed ? CGRectMake(start, row - LWPrimary / 2, MAX(0, end - start), LWPrimary)
                                : CGRectMake(center - LWPrimary / 2, row - LWPrimary / 2, LWPrimary, LWPrimary);
    self.volume.frame = CGRectMake(LWVolumeInset, height - LWSliderBottom - LWTouch / 2, width - 2 * LWVolumeInset, LWTouch);
}
@end
