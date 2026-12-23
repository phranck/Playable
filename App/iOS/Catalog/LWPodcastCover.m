#import "LWPodcastCover.h"
#import "LWCatalogViewController.h"
#import "LWArtworkView.h"
#import "LWPodcastPresentation.h"

/// Scale the geometry from the Mac's `LWConstants.m` and `LWChannelGridFlowLayout.m` together.
static const CGFloat LWReferenceEdge = 156;
/// Marks stop growing at this cover edge. The separate state badge has the same size.
static const CGFloat LWMaximumBadgeEdge = 176;
/// Both the capsule and the circle have this inner height on the reference cover.
static const CGFloat LWShapeHeight = 26;
/// The backdrop separates the marks from busy artwork.
static const CGFloat LWRing = 4;
/// The rim follows the appearance even when the artwork stays unchanged.
static const CGFloat LWOutline = 2;
/// One and a half rings project beyond the right edge of the cover.
static const CGFloat LWOverhang = 1.5 * LWRing;
/// Another ring at the top keeps the colored shapes clearly above the edge.
static const CGFloat LWTopOverhang = LWOverhang + LWRing;
/// The separation between rings is one ring width on the Mac.
static const CGFloat LWGap = LWRing;
/// Padding on each side of the capitals.
static const CGFloat LWWordInset = 8;
/// Type and symbol sizes follow the cover rather than determining the height of the marks.
static const CGFloat LWWordSize = 13;
/// Keep the lettering legible on the smaller list and three-column covers.
static const CGFloat LWMinimumWordSize = 11;
/// The thumb remains smaller than the colored disc.
static const CGFloat LWThumbSize = 16;
/// The cover corners match the inset Mac artwork.
static const CGFloat LWCornerRadius = 6;
/// The light rim adds the same share of white as the Mac badge.
static const CGFloat LWRimWhite = 0.4;
/// Playable subscription blue from `NSColor+Playable.m`.
static const NSUInteger LWFavoriteBlue = 0x007fcf;

/**
 Converts an sRGB sample from the paired mockups to a UIKit color.
 @param rgb Packed red, green and blue components, eight bits each.
 @returns An opaque fill behind the white lettering.
 */
static UIColor *LWFill(NSUInteger rgb) {
    /// Each packed component covers the entire byte range.
    const CGFloat maximum = UINT8_MAX;
    return [UIColor colorWithRed:(rgb >> 16) / maximum green:((rgb >> 8) & UINT8_MAX) / maximum blue:(rgb & UINT8_MAX) / maximum alpha:1];
}

/**
 Uses the sRGB samples from mockups 01 and 02. Darken red and purple to keep white text above 4.5:1.
 @param state Actual channel state, independent of playback and filter choice.
 @param dark True for a dark surface, false by default.
 @returns The state fill, or `nil` for either hidden state.
 */
static UIColor *LWStateFill(LWChannelState state, BOOL dark) {
    switch (state) {
        case LWChannelStatePreshow:  return LWFill(dark ? 0x897400 : 0x8f7200);
        case LWChannelStateLive:     return LWFill(dark ? 0xe82103 : 0xe82105);
        case LWChannelStateBreak:    return LWFill(dark ? 0xbc5900 : 0xbd5900);
        case LWChannelStatePostShow: return LWFill(dark ? 0x00828b : 0x008089);
        case LWChannelStateOnline:   return LWFill(dark ? 0x1d8737 : 0x24873c);
        case LWChannelStateTest:     return LWFill(0xbf32d6);
        case LWChannelStateOffline:
        case LWChannelStateUndefined: return nil;
    }
}

/// Both badges are siblings of the clipped image, so their overhang remains visible.
@interface LWPodcastCover ()
/// The only layer that clips the artwork.
@property (nonatomic, strong) LWArtworkView *artwork;
/// Both marks crossfade together when the favorite or a long word changes their positions.
@property (nonatomic, strong) UIView *badges;
/// Backdrop around the state word, hidden when absent.
@property (nonatomic, strong) UIView *capsule;
/// White capitals on the state fill.
@property (nonatomic, strong) UILabel *word;
/// Backdrop around the favorite mark, hidden by default.
@property (nonatomic, strong) UIView *disc;
/// A passive symbol that does not intercept cell selection.
@property (nonatomic, strong) UIImageView *thumb;
/// The state displayed on this binding, undefined after reuse.
@property (nonatomic) LWChannelState state;
@end

@implementation LWPodcastCover

+ (UIColor *)favoriteColor { return LWFill(LWFavoriteBlue); }

+ (UIColor *)fillForState:(LWChannelState)state dark:(BOOL)dark { return LWStateFill(state, dark); }

/** Creates the reusable layers once.
 @param frame Initial bounds supplied by the containing view.
 @returns An unmarked cover.
 */
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.userInteractionEnabled = NO;
    _artwork = LWArtworkView.new;
    _artwork.clipsToBounds = YES;
    [self addSubview:_artwork];
    _badges = UIView.new;
    [self addSubview:_badges];
    _capsule = UIView.new;
    _word = UILabel.new;
    _word.textAlignment = NSTextAlignmentCenter;
    _word.textColor = UIColor.whiteColor;
    _word.numberOfLines = 0;
    _word.lineBreakMode = NSLineBreakByWordWrapping;
    UIView *fill = UIView.new;
    [_capsule addSubview:fill];
    [fill addSubview:_word];
    [_badges addSubview:_capsule];
    _disc = UIView.new;
    _thumb = UIImageView.new;
    _thumb.contentMode = UIViewContentModeCenter;
    _thumb.tintColor = UIColor.whiteColor;
    [_disc addSubview:_thumb];
    [_badges addSubview:_disc];
    [self showMarksForChannel:nil favorite:NO];
    return self;
}

- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite {
    [self.artwork showArtworkForChannel:channel];
    [self showMarksForChannel:channel favorite:favorite];
}

+ (void)configureThumb:(UIButton *)button favorite:(BOOL)favorite {
    /// A configuration update keeps the button and VoiceOver focus in place.
    UIButtonConfiguration *config = button.configuration;
    config.image = [self thumbForFavorite:favorite];
    button.symbolAnimationEnabled = LWMotionForView(button) == LWViewMotionMove;
    button.configuration = config;
    button.accessibilityLabel = [self actionTitleForFavorite:favorite];
}

+ (UIImage *)thumbForFavorite:(BOOL)favorite {
    return [UIImage systemImageNamed:favorite ? @"hand.thumbsup.fill" : @"hand.thumbsup"];
}

+ (NSString *)actionTitleForFavorite:(BOOL)favorite {
    return favorite ? NSLocalizedString(@"Unfollow Podcast", @"Remove a favorite") : NSLocalizedString(@"Follow Podcast", @"Add a favorite");
}

/**
 Updates the marks independently of the artwork request.
 @param channel Published podcast or `nil` to clear the marks.
 @param favorite Current local selection, including pending changes.
 */
- (void)showMarksForChannel:(LWChannel *)channel favorite:(BOOL)favorite {
    /// Compare the visible marks so changes between two unmarked states remain silent.
    NSString *word = channel.badgeText.localizedUppercaseString;
    if (!channel) {
        [self.badges.layer removeAnimationForKey:kCATransition];
    } else if (self.disc.hidden == favorite || ![(word ?: @"") isEqual:self.word.text ?: @""]) {
        LWCrossfade(self.badges);
    }
    self.state = channel ? channel.state : LWChannelStateUndefined;
    self.word.text = word;
    self.capsule.hidden = !self.word.text.length;
    self.disc.hidden = !favorite;
    [self setNeedsLayout];
}

- (NSString *)marks {
    /// VoiceOver reads the two marks in the same order as the artwork.
    NSMutableArray *labels = NSMutableArray.new;
    if (!self.capsule.hidden) [labels addObject:self.word.text.localizedCapitalizedString];
    if (!self.disc.hidden) [labels addObject:NSLocalizedString(@"Favorite", @"Followed podcast")];
    return [labels componentsJoinedByString:@", "];
}

/**
 Draws the same ring and rim around a word and a thumb.
 @param ring Outer backdrop view containing a single colored subview.
 @param rect Outer bounds including the overhang.
 @param fill Resolved appearance color for the mark.
 @param scale Ratio to the reference artwork edge.
 */
- (void)placeRing:(UIView *)ring frame:(CGRect)rect fill:(UIColor *)fill scale:(CGFloat)scale {
    ring.frame = rect;
    /// Wrapped words grow vertically while keeping the original end radii.
    ring.layer.cornerRadius = (LWShapeHeight / 2 + LWRing) * scale;
    ring.backgroundColor = self.superview.backgroundColor ?: UIColor.systemGroupedBackgroundColor;
    /// The mark is inset equally on all sides, leaving the backdrop visible.
    UIView *mark = ring.subviews.firstObject;
    mark.frame = CGRectInset(ring.bounds, LWRing * scale, LWRing * scale);
    mark.layer.cornerRadius = LWShapeHeight * scale / 2;
    mark.clipsToBounds = YES;
    mark.backgroundColor = fill;
    mark.layer.borderWidth = LWOutline * scale;
    /// The translucent white stroke blends with the opaque fill underneath it.
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    mark.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:dark ? 1 : LWRimWhite].CGColor;
}

/// UIKit tracks the appearance read during layout on iOS 18 and later.
- (void)layoutSubviews {
    [super layoutSubviews];
    /// A larger detail cover keeps the same mark size as the catalog.
    CGFloat edge = CGRectGetWidth(self.bounds);
    if (edge <= 0) return;
    CGFloat scale = MAX(LWMinimumWordSize / LWWordSize, MIN(edge, LWMaximumBadgeEdge) / LWReferenceEdge);
    self.artwork.frame = self.badges.frame = self.bounds;
    self.artwork.layer.cornerRadius = LWCornerRadius * scale;
    /// Both shapes share the outer diameter and top coordinate.
    CGFloat diameter = (LWShapeHeight + 2 * LWRing) * scale;
    CGFloat top = -LWTopOverhang * scale;
    CGFloat corner = CGRectGetMaxX(self.bounds) + LWOverhang * scale;
    CGFloat right = corner;
    CGFloat discTop = top;
    if (!self.capsule.hidden) {
        self.word.font = [UIFont boldSystemFontOfSize:LWWordSize * scale];
        CGFloat padding = LWWordInset * scale;
        CGFloat inset = padding + LWRing * scale;
        CGFloat wordWidth = ceil([self.word.text sizeWithAttributes:@{NSFontAttributeName: self.word.font}].width);
        /// The thumb gets the corner unless the localized capitals need the whole width for one line.
        CGFloat beside = corner - diameter - LWGap * scale;
        BOOL stacked = !self.disc.hidden && wordWidth > floor(beside - 2 * inset);
        if (!self.disc.hidden && !stacked) right = beside;
        CGFloat textWidth = MIN(MAX(1, floor(right - 2 * inset)), wordWidth);
        CGSize text = [self.word sizeThatFits:CGSizeMake(textWidth, CGFLOAT_MAX)];
        CGFloat width = textWidth + 2 * inset;
        CGFloat height = MAX(diameter, MIN(edge - top, ceil(text.height) + 4 * LWRing * scale));
        UIColor *fill = LWStateFill(self.state, self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark);
        [self placeRing:self.capsule frame:CGRectMake(right - width, top, width, height) fill:fill scale:scale];
        CGFloat innerHeight = CGRectGetHeight(self.word.superview.bounds);
        CGFloat textHeight = MIN(ceil(text.height), innerHeight - 2 * LWOutline * scale);
        self.word.frame = CGRectMake(padding, (innerHeight - textHeight) / 2, textWidth, textHeight);
        if (stacked) discTop = CGRectGetMaxY(self.capsule.frame) + LWGap * scale;
    }
    if (!self.disc.hidden) {
        self.thumb.image = [UIImage systemImageNamed:@"hand.thumbsup.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:LWThumbSize * scale]];
        [self placeRing:self.disc frame:CGRectMake(corner - diameter, discTop, diameter, diameter) fill:LWPodcastCover.favoriteColor scale:scale];
    }
}

@end

/// Ratio of the separate badge to the reference cover.
static const CGFloat LWBadgeScale = LWMaximumBadgeEdge / LWReferenceEdge;

@interface LWStateBadge ()
/// White capitals above the fill. A bar recolors a label that is its own background.
@property (nonatomic, strong) UILabel *word;
/// State behind the current fill, undefined while hidden.
@property (nonatomic) LWChannelState state;
@end

@implementation LWStateBadge

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.word = UILabel.new;
    self.word.font = [UIFont boldSystemFontOfSize:LWWordSize * LWBadgeScale];
    self.word.textColor = UIColor.whiteColor;
    self.word.textAlignment = NSTextAlignmentCenter;
    [self addSubview:self.word];
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText;
    self.layer.borderWidth = LWOutline * LWBadgeScale;
    [self showChannel:nil];
    return self;
}

- (NSString *)text { return self.word.text; }

- (void)showChannel:(LWChannel *)channel {
    NSString *word = channel.badgeText.localizedUppercaseString;
    if (self.window && ![(word ?: @"") isEqual:self.text ?: @""]) LWCrossfade(self);
    self.state = channel ? channel.state : LWChannelStateUndefined;
    self.word.text = word;
    self.accessibilityLabel = channel.badgeText;
    self.hidden = !word.length;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(ceil(self.word.intrinsicContentSize.width + 2 * LWWordInset * LWBadgeScale), round(LWShapeHeight * LWBadgeScale));
}

/// UIKit tracks the appearance read during layout on iOS 18 and later.
- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    self.word.frame = self.bounds;
    self.layer.cornerRadius = CGRectGetHeight(self.bounds) / 2;
    self.backgroundColor = LWStateFill(self.state, dark);
    self.layer.borderColor = [UIColor.whiteColor colorWithAlphaComponent:dark ? 1 : LWRimWhite].CGColor;
}

@end
