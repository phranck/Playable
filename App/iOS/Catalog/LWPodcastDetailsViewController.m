#import "LWPodcastDetailsViewController.h"
#import "LWPodcastPresentation.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"

/// Layout measurements from the 393 point sheet in mockups 06 and 25.
static const CGFloat LWDetailEdge = 195;
/// Allow the full badge to project above the cover beneath the navigation bar.
static const CGFloat LWDetailInset = 16;
/// Sections have more separation than adjacent metadata fields.
static const CGFloat LWSectionGap = 20;
/// Closely grouped text fields remain independently selectable.
static const CGFloat LWFieldGap = 4;
/// Link rows in mockup 26 use the same height regardless of icon choice.
static const CGFloat LWLinkHeight = 54;
/// Horizontal gap between the symbol and link title.
static const CGFloat LWLinkGap = 12;
/// Group rounding from the white panel in mockup 25.
static const CGFloat LWLinkRadius = 20;

/**
 Creates a text field whose full height participates in the outer scroll view.
 @param font Scalable typeface for this metadata field.
 @param color Semantic label color for the field hierarchy.
 @returns A selectable, noneditable multiline view without editing margins.
 */
static UITextView *LWSelectableText(UIFont *font, UIColor *color) {
    /// Native selection handles provide copy, including partial selections in long descriptions.
    UITextView *text = UITextView.new;
    text.editable = NO;
    text.selectable = YES;
    text.scrollEnabled = NO;
    text.backgroundColor = UIColor.clearColor;
    text.textContainerInset = UIEdgeInsetsZero;
    text.textContainer.lineFragmentPadding = 0;
    text.textAlignment = NSTextAlignmentCenter;
    text.textColor = color;
    text.font = font;
    text.adjustsFontForContentSizeCategory = YES;
    return text;
}

/**
 Avoids resetting the selection when a count changes or the same object is fetched again.
 @param field Metadata field to update.
 @param value Optional text. Absent fields collapse in the stack.
 */
static void LWUpdateText(UITextView *field, NSString *value) {
    field.hidden = !value.length;
    if (![field.text isEqualToString:value ?: @""]) field.text = value;
}

/// The scroll hierarchy stays in place during LiveQuery updates.
@interface LWPodcastDetailsViewController ()
/// Bound on first presentation and used to find fresh metadata independently of the filter.
@property (nonatomic, copy) NSString *channelID;
/// The same artwork and status presentation as the grid.
@property (nonatomic, strong) LWPodcastCover *cover;
/// Selectable podcast name, also the accessibility heading.
@property (nonatomic, strong) UITextView *name;
/// Publisher, collapsed when absent.
@property (nonatomic, strong) UITextView *creator;
/// The current audience or follower count.
@property (nonatomic, strong) UILabel *audience;
/// Optional real controls supplied by the player and subscription owners.
@property (nonatomic, strong) UIStackView *actions;
/// Untruncated, selectable podcast description.
@property (nonatomic, strong) UITextView *summary;
/// A group containing just the links provided by this podcast.
@property (nonatomic, strong) UIStackView *links;
/// The last published object for which actions were built, initially absent.
@property (nonatomic, weak) PFObject *actionSource;
/// The subscription state that supplied the current action, initially false.
@property (nonatomic) BOOL followed;
@end

@implementation LWPodcastDetailsViewController

/// Sets up the native back navigation and one vertical scrolling surface for every text size.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    /// The safe area keeps the badge away from the back button and any bottom accessory.
    UIScrollView *scroll = UIScrollView.new;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    [self.view addSubview:scroll];
    /// The cover sits centered in its own row, while text uses the entire available width.
    UIView *artRow = UIView.new;
    self.cover = LWPodcastCover.new;
    self.cover.translatesAutoresizingMaskIntoConstraints = NO;
    [artRow addSubview:self.cover];
    /// A rounded, bold title distinguishes the podcast from its creator in mockup 06.
    UIFontDescriptor *descriptor = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleTitle1] fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    self.name = LWSelectableText([UIFont fontWithDescriptor:[descriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0], UIColor.labelColor);
    self.name.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.creator = LWSelectableText([UIFont preferredFontForTextStyle:UIFontTextStyleBody], UIColor.secondaryLabelColor);
    self.audience = UILabel.new;
    self.audience.adjustsFontForContentSizeCategory = YES;
    self.audience.textColor = UIColor.secondaryLabelColor;
    self.audience.textAlignment = NSTextAlignmentCenter;
    self.audience.font = self.creator.font;
    self.audience.numberOfLines = 0;
    self.actions = UIStackView.new;
    self.actions.spacing = LWLinkGap;
    self.actions.distribution = UIStackViewDistributionFillEqually;
    self.summary = LWSelectableText(self.creator.font, UIColor.labelColor);
    self.links = UIStackView.new;
    self.links.axis = UILayoutConstraintAxisVertical;
    self.links.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.links.layer.cornerRadius = LWLinkRadius;
    self.links.layer.cornerCurve = kCACornerCurveContinuous;
    self.links.clipsToBounds = YES;
    /// Consecutive metadata fields collapse naturally if the creator is absent.
    UIStackView *fields = [[UIStackView alloc] initWithArrangedSubviews:@[self.name, self.creator, self.audience]];
    fields.axis = UILayoutConstraintAxisVertical;
    fields.spacing = LWFieldGap;
    /// Hidden groups occupy no space, including when a live show goes offline.
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[artRow, fields, self.actions, self.summary, self.links]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = LWSectionGap;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];
    /// The content guide defines scroll extent. The frame guide fixes line wrapping.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:LWDetailInset],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-LWDetailInset],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:LWDetailInset],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-LWDetailInset],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-2 * LWDetailInset],
        [self.cover.centerXAnchor constraintEqualToAnchor:artRow.centerXAnchor],
        [self.cover.topAnchor constraintEqualToAnchor:artRow.topAnchor],
        [self.cover.bottomAnchor constraintEqualToAnchor:artRow.bottomAnchor],
        [self.cover.widthAnchor constraintEqualToConstant:LWDetailEdge],
        [self.cover.heightAnchor constraintEqualToAnchor:self.cover.widthAnchor]
    ]];
}

/**
 Uses the native link action for activation and announces the destination as a link.
 @param link Public web action supplied by the current channel.
 @returns A full-width row with a trailing external navigation indicator.
 */
- (UIButton *)rowForLink:(UIAction *)link {
    /// Let the system button adjust the text and symbol together.
    UIButtonConfiguration *configuration = UIButtonConfiguration.plainButtonConfiguration;
    configuration.baseForegroundColor = UIColor.labelColor;
    configuration.imagePadding = LWLinkGap;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(LWLinkGap, LWSectionGap, LWLinkGap, 2 * LWSectionGap);
    /// The arrow is decorative and never a separate target.
    UIButton *row = [UIButton buttonWithConfiguration:configuration primaryAction:link];
    row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    row.accessibilityTraits = UIAccessibilityTraitLink;
    row.titleLabel.numberOfLines = 0;
    /// A trailing indicator makes the external destination visible without repeating the URL.
    UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.right"]];
    arrow.translatesAutoresizingMaskIntoConstraints = NO;
    arrow.tintColor = UIColor.secondaryLabelColor;
    [row addSubview:arrow];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:LWLinkHeight],
        [arrow.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [arrow.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-LWSectionGap]
    ]];
    return row;
}

- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite listen:(LWPodcastActionProvider)listen follow:(LWPodcastActionProvider)follow {
    self.channelID = channel.channelId;
    [self loadViewIfNeeded];
    /// A changed field can alter the height of every row below it. A count alone stays local.
    NSString *audience = channel.audienceText;
    BOOL rebuild = self.actionSource != channel.parseObject || self.followed != favorite;
    if (rebuild || ![self.name.text isEqual:channel.podcastTitle] || ![self.creator.text isEqual:channel.podcastCreator ?: @""] ||
        ![self.summary.text isEqual:channel.podcastSummary ?: @""]) {
        LWCrossfade(self.view);
    } else if (![self.audience.text isEqual:audience]) {
        LWCrossfade(self.audience);
    }
    self.cover.artwork.pixelLimit = [LWArtworkView pixelsForEdge:LWDetailEdge scale:self.artworkScale ?: self.traitCollection.displayScale];
    self.cover.artwork.revision = self.artworkRevision;
    [self.cover showChannel:channel favorite:favorite];
    self.cover.isAccessibilityElement = self.cover.marks.length > 0;
    self.cover.accessibilityLabel = self.cover.marks;
    LWUpdateText(self.name, channel.podcastTitle);
    LWUpdateText(self.creator, channel.podcastCreator);
    LWUpdateText(self.summary, channel.podcastSummary);
    self.audience.text = audience;
    if (!rebuild) return;
    self.actionSource = channel.parseObject;
    self.followed = favorite;
    for (UIView *view in self.actions.arrangedSubviews) [view removeFromSuperview];
    /// Availability comes from the same predicate as the section and the audience count.
    UIAction *playback = channel.isLive && listen ? listen(channel) : nil;
    /// There is no inactive control when the app lacks a subscription handler.
    UIAction *subscription = follow ? follow(channel) : nil;
    if (playback) [self.actions addArrangedSubview:[UIButton buttonWithConfiguration:UIButtonConfiguration.filledButtonConfiguration primaryAction:playback]];
    if (subscription) [self.actions addArrangedSubview:[UIButton buttonWithConfiguration:UIButtonConfiguration.tintedButtonConfiguration primaryAction:subscription]];
    self.actions.hidden = !self.actions.arrangedSubviews.count;
    for (UIView *view in self.links.arrangedSubviews) [view removeFromSuperview];
    for (UIAction *link in channel.podcastLinks) {
        if (self.links.arrangedSubviews.count) {
            /// Use a physical pixel for the divider on all display scales.
            UIView *separator = UIView.new;
            separator.backgroundColor = UIColor.separatorColor;
            [separator.heightAnchor constraintEqualToConstant:1 / MAX(1, self.traitCollection.displayScale)].active = YES;
            [self.links addArrangedSubview:separator];
        }
        [self.links addArrangedSubview:[self rowForLink:link]];
    }
    self.links.hidden = !self.links.arrangedSubviews.count;
}

@end
