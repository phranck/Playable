#import "LWPodcastCell.h"
#import "LWCatalogViewController.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"
#import "LWPodcastPresentation.h"

/// The two text lines begin just below the image in mockup 01b.
static const CGFloat LWCaptionInset = 4;
/// Reserve two caption lines beneath the artwork at standard text sizes.
static const CGFloat LWMinimumCaptionHeight = 44;
/// Allow wrapping as the letters grow. The complete title is also selectable in details.
static const NSInteger LWExpandedLines = 2;

/// Cells retain their subviews, never the channel that previously occupied the same position.
@interface LWPodcastCell ()
/// Artwork with marks, unclipped at the top and right.
@property (nonatomic, strong) LWPodcastCover *cover;
/// Both captions share one dissolve independent of the artwork.
@property (nonatomic, strong) UIView *metadata;
/// One line by default, with extra space at large sizes.
@property (nonatomic, strong) UILabel *name;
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
    _audience = UILabel.new;
    for (UILabel *label in @[_name, _audience]) {
        label.textColor = label == _name ? UIColor.labelColor : UIColor.secondaryLabelColor;
        label.adjustsFontForContentSizeCategory = YES;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.textAlignment = NSTextAlignmentCenter;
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

+ (CGFloat)captionHeightForTraits:(UITraitCollection *)traits {
    /// Both fields reserve their maximum height so row spacing is independent of reuse.
    const NSInteger fields = 2;
    return MAX(LWMinimumCaptionHeight, LWCaptionInset + fields * [self linesForTraits:traits] * ceil([self captionFont:traits].lineHeight));
}

/// The label frames follow the actual line count, keeping short names close to their audience.
- (void)layoutSubviews {
    [super layoutSubviews];
    self.metadata.frame = self.contentView.bounds;
    CGFloat edge = CGRectGetWidth(self.contentView.bounds);
    self.cover.frame = CGRectMake(0, 0, edge, edge);
    CGFloat top = edge + LWCaptionInset;
    for (UILabel *label in @[self.name, self.audience]) {
        label.font = [self.class captionFont:self.traitCollection];
        label.numberOfLines = [self.class linesForTraits:self.traitCollection];
        CGFloat height = MIN([label sizeThatFits:CGSizeMake(edge, CGFLOAT_MAX)].height, label.numberOfLines * ceil(label.font.lineHeight));
        label.frame = CGRectMake(0, top, edge, height);
        top += height;
    }
}

- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite revision:(NSUInteger)revision {
    /// Compare rendered strings because the manager updates the same channel in place.
    NSString *title = channel.podcastTitle;
    NSString *audience = channel.audienceText;
    if ([self.accessibilityIdentifier isEqual:channel.channelId]) {
        if (![title isEqual:self.name.text]) LWCrossfade(self.metadata);
        else if (![audience isEqual:self.audience.text]) LWCrossfade(self.audience);
    }
    self.cover.artwork.revision = revision;
    [self.cover showChannel:channel favorite:favorite];
    self.name.text = title;
    self.audience.text = audience;
    self.accessibilityLabel = self.name.text;
    /// The marks announce the broadcast state and the subscription.
    NSMutableArray *values = NSMutableArray.new;
    if (self.cover.marks.length) [values addObject:self.cover.marks];
    [values addObject:self.audience.text];
    self.accessibilityValue = [values componentsJoinedByString:@", "];
    self.accessibilityIdentifier = channel.channelId;
    [self setNeedsLayout];
}

/// End the binding even if this cell stays in the reuse pool.
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.metadata.layer removeAnimationForKey:kCATransition];
    [self.audience.layer removeAnimationForKey:kCATransition];
    self.accessibilityIdentifier = nil;
    [self.cover showChannel:nil favorite:NO];
}

@end
