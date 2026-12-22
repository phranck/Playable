#import "LWPodcastCell.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"
#import "LWPodcastPresentation.h"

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
    [self.contentView addSubview:_cover];
    _name = UILabel.new;
    _creator = UILabel.new;
    _status = UILabel.new;
    _audience = UILabel.new;
    _disclosure = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.forward"]];
    _disclosure.tintColor = UIColor.tertiaryLabelColor;
    _disclosure.contentMode = UIViewContentModeScaleAspectFit;
    [self.contentView addSubview:_disclosure];
    for (UILabel *label in @[_name, _creator, _status, _audience]) {
        label.textColor = label == _name || label == _status ? UIColor.labelColor : UIColor.secondaryLabelColor;
        label.adjustsFontForContentSizeCategory = YES;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.contentView addSubview:label];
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
    self.showsList = list;
    self.cover.artwork.revision = revision;
    [self.cover showChannel:channel favorite:favorite];
    self.name.text = channel.podcastTitle;
    self.creator.text = channel.podcastCreator;
    self.creator.hidden = !list || !self.creator.text.length;
    self.status.hidden = self.disclosure.hidden = !list;
    self.status.text = channel.badgeText ?: (channel.state == LWChannelStateOffline ? NSLocalizedString(@"Offline", @"Podcast is offline")
                                                                                   : NSLocalizedString(@"Unknown", @"Podcast status is undefined"));
    self.audience.text = channel.audienceText;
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

/// End the binding even if this cell stays in the reuse pool.
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.cover showChannel:nil favorite:NO];
}

@end
