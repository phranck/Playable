#import "LWPodcastCell.h"
#import "LWCatalogViewController.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"
#import "LWPodcastPresentation.h"

/// Keep cover travel short enough for consecutive switches to feel continuous.
static const NSTimeInterval LWLayoutDuration = 0.3;
/// Dedicated keys leave image loading and badge transitions independent of movement.
static NSString *const LWCoverMotionKey = @"LWCoverMotion";
/// Separate opacity changes let newly visible covers and captions appear together.
static NSString *const LWArrivalKey = @"LWArrival";

/// The two text lines begin just below the image in mockup 01b.
static const CGFloat LWCaptionInset = 4;
/// The list keeps room for both marks and a separate column of metadata.
static const CGFloat LWListEdge = 108;
/// Leaves space between the outer thumb and the leading edge of each list label.
static const CGFloat LWListGap = 16;
/// Reserve two caption lines beneath the artwork at standard text sizes.
static const CGFloat LWMinimumCaptionHeight = 44;
/// Allow wrapping as the letters grow. The complete title is also selectable in details.
static const NSInteger LWExpandedLines = 2;

/// Cells retain their subviews, never the channel that previously occupied the same position.
@interface LWPodcastCell ()
/// Artwork with marks, unclipped at the top and right.
@property (nonatomic, strong) LWPodcastCover *cover;
/// Text and disclosure share one opacity change independent of the moving artwork.
@property (nonatomic, strong) UIView *metadata;
/// One line by default, with extra space at large sizes.
@property (nonatomic, strong) UILabel *name;
/// List metadata is hidden for tiles and collapses when a creator is missing.
@property (nonatomic, strong) UILabel *creator;
/// List rows spell out the state even for podcasts without a badge.
@property (nonatomic, strong) UILabel *status;
/// A passive disclosure indicator reserves the trailing edge in list mode.
@property (nonatomic, strong) UIImageView *disclosure;
/// The same cell can change layouts without entering the reuse pool.
@property (nonatomic) BOOL showsList;
/// Listener or follower count, depending on actual availability.
@property (nonatomic, strong) UILabel *audience;
@end

@implementation LWPodcastCell

/**
 Builds the visual hierarchy once. VoiceOver gets the complete title even when it wraps or truncates.
 @param frame Initial frame supplied by the collection layout.
 @returns A reusable catalog item.
 */
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.clipsToBounds = NO;
    self.contentView.clipsToBounds = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitButton;
    _cover = LWPodcastCover.new;
    _metadata = UIView.new;
    _metadata.userInteractionEnabled = NO;
    [self.contentView addSubview:_metadata];
    [self.contentView addSubview:_cover];
    _name = UILabel.new;
    _creator = UILabel.new;
    _status = UILabel.new;
    _audience = UILabel.new;
    _disclosure = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]];
    _disclosure.tintColor = UIColor.tertiaryLabelColor;
    _disclosure.contentMode = UIViewContentModeScaleAspectFit;
    [_metadata addSubview:_disclosure];
    for (UILabel *label in @[_name, _creator, _status, _audience]) {
        label.textColor = label == _name || label == _status ? UIColor.labelColor : UIColor.secondaryLabelColor;
        label.adjustsFontForContentSizeCategory = YES;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [_metadata addSubview:label];
    }
    return self;
}

/**
 Allocates space for wrapping before a larger font can push the count onto the next cover.
 @param traits Current content size category.
 @returns One line per field at default size and up to two at larger sizes.
 */
+ (NSInteger)linesForTraits:(UITraitCollection *)traits {
    return UIContentSizeCategoryCompareToCategory(traits.preferredContentSizeCategory, UIContentSizeCategoryLarge) == NSOrderedDescending ? LWExpandedLines : 1;
}

/**
 Uses a single metric for the two equal-weight captions in mockup 01b.
 @param traits Current Dynamic Type and accessibility settings.
 @returns The preferred typeface at the user's size.
 */
+ (UIFont *)captionFont:(UITraitCollection *)traits {
    return [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:traits];
}

+ (NSUInteger)artworkPixelsForGridEdge:(CGFloat)edge scale:(CGFloat)scale {
    return [LWArtworkView pixelsForEdge:MAX(edge, LWListEdge) scale:scale];
}

+ (CGFloat)captionHeightForTraits:(UITraitCollection *)traits {
    /// Both fields reserve their maximum height so row spacing is independent of reuse.
    const NSInteger fields = 2;
    return MAX(LWMinimumCaptionHeight, LWCaptionInset + fields * [self linesForTraits:traits] * ceil([self captionFont:traits].lineHeight));
}

+ (CGFloat)listHeightForTraits:(UITraitCollection *)traits {
    /// A headline and three subordinate lines can each wrap at larger text sizes.
    UIFont *title = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline compatibleWithTraitCollection:traits];
    CGFloat lines = ceil(title.lineHeight) + 3 * ceil([self captionFont:traits].lineHeight);
    return MAX(LWListEdge, lines * [self linesForTraits:traits] + 3 * LWCaptionInset);
}

/// The label frames follow the actual line count, keeping short names close to their audience.
- (void)layoutSubviews {
    [super layoutSubviews];
    self.metadata.frame = self.contentView.bounds;
    CGSize size = self.contentView.bounds.size;
    CGFloat edge = self.showsList ? LWListEdge : size.width;
    self.cover.frame = CGRectMake(0, 0, edge, edge);
    CGFloat left = self.showsList ? edge + LWListGap : 0;
    CGFloat top = self.showsList ? 0 : edge + LWCaptionInset;
    CGFloat width = size.width;
    if (self.showsList) {
        CGSize arrow = self.disclosure.intrinsicContentSize;
        self.disclosure.frame = CGRectMake(size.width - arrow.width, (size.height - arrow.height) / 2, arrow.width, arrow.height);
        width = MAX(1, CGRectGetMinX(self.disclosure.frame) - LWListGap - left);
    }
    NSArray<UILabel *> *labels = @[self.name, self.creator, self.status, self.audience];
    for (UILabel *label in labels) {
        if (label.hidden) continue;
        label.textAlignment = self.showsList ? NSTextAlignmentNatural : NSTextAlignmentCenter;
        label.font = self.showsList && label == self.name ? [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline compatibleWithTraitCollection:self.traitCollection] : [self.class captionFont:self.traitCollection];
        label.numberOfLines = [self.class linesForTraits:self.traitCollection];
        CGFloat height = MIN([label sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height, label.numberOfLines * ceil(label.font.lineHeight));
        label.frame = CGRectMake(left, top, width, height);
        top += height + (self.showsList ? LWCaptionInset : 0);
    }
    if (self.showsList) {
        /// Only center a short text block. Large text starts beside the cover.
        CGFloat inset = MAX(0, (edge - top + LWCaptionInset) / 2);
        for (UILabel *label in labels) if (!label.hidden) label.frame = CGRectOffset(label.frame, 0, inset);
    }
}

- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite list:(BOOL)list revision:(NSUInteger)revision {
    /// Compare rendered strings because the manager updates the same channel in place.
    NSString *title = channel.podcastTitle;
    NSString *creator = channel.podcastCreator;
    NSString *status = channel.badgeText ?: (channel.state == LWChannelStateOffline ? NSLocalizedString(@"Offline", @"Podcast is offline")
                                                                                   : NSLocalizedString(@"Unknown", @"Podcast status is undefined"));
    NSString *audience = channel.audienceText;
    if (list == self.showsList && [self.accessibilityIdentifier isEqual:channel.channelId]) {
        if (![title isEqual:self.name.text] || (list && (![status isEqual:self.status.text] || ![(creator ?: @"") isEqual:self.creator.text ?: @""]))) {
            LWCrossfade(self.metadata);
        } else if (![audience isEqual:self.audience.text]) {
            LWCrossfade(self.audience);
        }
    }
    self.showsList = list;
    self.cover.artwork.revision = revision;
    [self.cover showChannel:channel favorite:favorite];
    self.name.text = title;
    self.creator.text = creator;
    self.creator.hidden = !list || !creator.length;
    self.status.hidden = self.disclosure.hidden = !list;
    self.status.text = status;
    self.audience.text = audience;
    self.accessibilityLabel = self.name.text;
    /// Announce the broadcast state exactly once, including when a favorite has no capsule.
    NSMutableArray *values = NSMutableArray.new;
    if (!self.creator.hidden) [values addObject:self.creator.text];
    if (list && !channel.badgeText) [values addObject:self.status.text];
    if (self.cover.marks.length) [values addObject:self.cover.marks];
    [values addObject:self.audience.text];
    self.accessibilityValue = [values componentsJoinedByString:@", "];
    self.accessibilityIdentifier = channel.channelId;
    [self setNeedsLayout];
}

- (void)animateFromCoverFrame:(CGRect)origin {
    /// Only presentation values change. Layout, hit testing and live updates use the final model.
    CABasicAnimation *arrival = [CABasicAnimation animationWithKeyPath:@"opacity"];
    arrival.fromValue = @0;
    arrival.toValue = @1;
    arrival.duration = LWLayoutDuration;
    arrival.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [self.metadata.layer addAnimation:arrival forKey:LWArrivalKey];
    /// A new podcast has no prior location in this viewport.
    CGRect target = self.cover.frame;
    if (CGRectIsEmpty(origin) || CGRectIsEmpty(target)) {
        [self.cover.layer addAnimation:arrival forKey:LWArrivalKey];
        return;
    }
    /// Scale around the center so the marks travel with the square image.
    CGFloat scale = CGRectGetWidth(origin) / CGRectGetWidth(target);
    CGAffineTransform start = CGAffineTransformMake(scale, 0, 0, scale, CGRectGetMidX(origin) - CGRectGetMidX(target),
                                                   CGRectGetMidY(origin) - CGRectGetMidY(target));
    if (CGAffineTransformIsIdentity(start)) return;
    /// The model transform stays at identity even if the collection recycles the cell midflight.
    CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"transform"];
    move.fromValue = [NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(start)];
    move.toValue = [NSValue valueWithCATransform3D:CATransform3DIdentity];
    move.duration = arrival.duration;
    move.timingFunction = arrival.timingFunction;
    [self.cover.layer addAnimation:move forKey:LWCoverMotionKey];
}

- (void)finishLayoutTransition {
    [self.cover.layer removeAnimationForKey:LWCoverMotionKey];
    [self.cover.layer removeAnimationForKey:LWArrivalKey];
    [self.metadata.layer removeAnimationForKey:LWArrivalKey];
}

/// End the binding even if this cell stays in the reuse pool.
- (void)prepareForReuse {
    [super prepareForReuse];
    [self finishLayoutTransition];
    [self.metadata.layer removeAnimationForKey:kCATransition];
    [self.audience.layer removeAnimationForKey:kCATransition];
    self.accessibilityIdentifier = nil;
    [self.cover showChannel:nil favorite:NO];
}

@end
