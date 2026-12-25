#import "LWPodcastDetailsViewController.h"
#import "LWPodcastPresentation.h"
#import "LWAppLanguage.h"
#import "LWCatalogMessageView.h"
#import "PFUser+Playable.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"
#import "LWCoverClouds.h"
#import "LWSettingsPreferences.h"
#import "LWPlayerPanel.h"

/// Layout measurements from the 393 point sheet in mockups 06 and 25.
static const CGFloat LWDetailEdge = 195;
/// Margin around the content, also between the navigation bar and the cover.
static const CGFloat LWDetailInset = 16;
/// The circular follow action in mockup 25 measures 144 pixels at threefold scale.
static const CGFloat LWFollowEdge = 48;
/// The live capsule in mockup 06 spans 573 pixels at threefold scale.
static const CGFloat LWListenWidth = 191;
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

/// Uses the measurements of a system button, so symbol and text line up in every row at every text size.
static UIButtonConfiguration *LWRowConfiguration(void) {
    UIButtonConfiguration *configuration = UIButtonConfiguration.plainButtonConfiguration;
    configuration.baseForegroundColor = UIColor.labelColor;
    configuration.imagePadding = LWLinkGap;
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(LWLinkGap, LWSectionGap, LWLinkGap, 2 * LWSectionGap);
    return configuration;
}

/// Names the day of the latest activity below the links. It looks like them, but there is nothing to tap.
@interface LWLastActivityRow : UIView
/// Localized day. The row keeps its last text while it is hidden.
@property (nonatomic, copy) NSString *day;
/// Draws the symbol, the name and, where one line is too narrow, the day below it.
@property (nonatomic, strong) UIButton *content;
/// The day at the trailing edge while it fits beside the name.
@property (nonatomic, strong) UILabel *trailing;
@end

@implementation LWLastActivityRow

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    UIButtonConfiguration *configuration = LWRowConfiguration();
    configuration.contentInsets = NSDirectionalEdgeInsetsMake(LWLinkGap, LWSectionGap, LWLinkGap, LWSectionGap);
    configuration.image = [UIImage systemImageNamed:@"clock"];
    configuration.title = NSLocalizedString(@"Last activity", @"Podcast details, followed by a day");
    configuration.subtitleTextAttributesTransformer = ^(NSDictionary<NSAttributedStringKey, id> *attributes) {
        NSMutableDictionary *text = attributes.mutableCopy;
        text[NSFontAttributeName] = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
        text[NSForegroundColorAttributeName] = LWCoverClouds.secondaryTextColor;
        return text;
    };
    _content = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
    _content.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    _content.titleLabel.numberOfLines = 0;
    _content.subtitleLabel.numberOfLines = 0;
    _trailing = UILabel.new;
    _trailing.adjustsFontForContentSizeCategory = YES;
    _trailing.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    _trailing.textColor = LWCoverClouds.secondaryTextColor;
    for (UIView *view in @[_content, _trailing]) {
        view.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:view];
    }
    self.userInteractionEnabled = NO;
    self.isAccessibilityElement = YES;
    self.accessibilityTraits = UIAccessibilityTraitStaticText;
    self.accessibilityLabel = configuration.title;
    [NSLayoutConstraint activateConstraints:@[
        [self.heightAnchor constraintGreaterThanOrEqualToConstant:LWLinkHeight],
        [_content.topAnchor constraintEqualToAnchor:self.topAnchor],
        [_content.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [_content.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
        [_content.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [_trailing.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        [_trailing.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-LWSectionGap]
    ]];
    [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class, UITraitLegibilityWeight.class] withAction:@selector(setNeedsLayout)];
    return self;
}

- (void)setDay:(NSString *)day {
    if ([_day isEqualToString:day]) return;
    _day = [day copy];
    self.trailing.text = day;
    self.accessibilityValue = day;
    [self arrangeDay];
}

/// Depends only on the width and the text size, so the pass that follows a change finds nothing left to do.
- (void)arrangeDay {
    if (!CGRectGetWidth(self.bounds)) return;
    UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody compatibleWithTraitCollection:self.traitCollection];
    CGFloat (^width)(NSString *) = ^(NSString *text) { return ceil([text sizeWithAttributes:@{NSFontAttributeName: font}].width); };
    CGFloat symbol = [self.content.configuration.image imageWithConfiguration:[UIImageSymbolConfiguration configurationWithFont:font]].size.width;
    CGFloat needed = 2 * LWSectionGap + symbol + LWLinkGap + width(self.accessibilityLabel) + LWSectionGap + width(self.day ?: @"");
    BOOL below = needed > CGRectGetWidth(self.bounds);
    self.trailing.hidden = below;
    NSString *subtitle = below ? self.day : nil;
    UIButtonConfiguration *configuration = self.content.configuration;
    if (configuration.subtitle == subtitle || [configuration.subtitle isEqualToString:subtitle]) return;
    configuration.subtitle = subtitle;
    self.content.configuration = configuration;
}

- (void)layoutSubviews {
    [self arrangeDay];
    [super layoutSubviews];
}

@end

/// The scroll hierarchy stays in place during LiveQuery updates.
@interface LWPodcastDetailsViewController ()
/// Bound on first presentation and used to find fresh metadata independently of the filter.
@property (nonatomic, copy) NSString *channelID;
/// The same background as in the full player, stationary behind the scrolling content.
@property (nonatomic, strong) LWCoverClouds *clouds;
/// Cover colors kept while another player color hides the clouds.
@property (nonatomic, copy) NSArray<UIColor *> *coverColors;
/// The player color setting also decides about the clouds here.
@property (nonatomic, strong) LWSettingsPreferences *preferences;
/// The same artwork as the grid, without its marks.
@property (nonatomic, strong) LWPodcastCover *cover;
/// Broadcast state at the height of the back button.
@property (nonatomic, strong) LWStateBadge *badge;
/// Selectable podcast name, also the accessibility heading.
@property (nonatomic, strong) UITextView *name;
/// Publisher, collapsed when absent.
@property (nonatomic, strong) UITextView *creator;
/// The current audience or follower count.
@property (nonatomic, strong) UILabel *audience;
/// Starts this podcast. Absent while it cannot be played.
@property (nonatomic, strong) UIButton *listenButton;
/// Changes on its own when the subscription does. Absent on a read-only page.
@property (nonatomic, strong) UIButton *thumb;
/// Action of the listen button, replaced with every fetched podcast.
@property (nonatomic, strong) UIAction *playback;
/// Visible link titles, so a refresh without changes stays invisible.
@property (nonatomic, copy) NSArray<NSString *> *linkTitles;
/// Optional real controls supplied by the player and subscription owners.
@property (nonatomic, strong) UIStackView *actions;
/// A failed write is recoverable even after the podcast leaves Favorites.
@property (nonatomic, strong) UIButton *retry;
/// Shared queue for both the follow action and retries. Absent for a read-only page.
@property (nonatomic, strong) LWPodcastFavorites *favorites;
/// Untruncated, selectable podcast description.
@property (nonatomic, strong) UITextView *summary;
/// A group containing just the links provided by this podcast.
@property (nonatomic, strong) UIStackView *links;
/// Closes the group with the latest activity. Absent while the podcast is on air or the day is unknown.
@property (nonatomic, strong) LWLastActivityRow *lastActivity;
/// Present only between a link and the latest activity.
@property (nonatomic, strong) UIView *activitySeparator;
/// Translucent surface of the link group, so the clouds stay visible behind it.
@property (nonatomic, strong) UIVisualEffectView *linkPanel;
/// The last published object for which actions were built, initially absent.
@property (nonatomic, weak) PFObject *actionSource;
/// Object of the registration that supplies the chat, initially absent. It changes with the one on air.
@property (nonatomic, weak) PFObject *playbackSource;
/// Current podcast, kept across count updates and replaced when the details change identity.
@property (nonatomic, strong) LWChannel *channel;
/// A live event can revoke the action before the next publication replaces the Parse object.
@property (nonatomic) BOOL offersPlayback;
/// The subscription state shown by the thumb, initially false.
@property (nonatomic) BOOL followed;
@end

@implementation LWPodcastDetailsViewController

/// Sets up the native back navigation and one vertical scrolling surface for every text size.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.clouds = LWCoverClouds.new;
    self.clouds.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.clouds];
    if (!self.preferences) self.preferences = [[LWSettingsPreferences alloc] initWithDefaults:NSUserDefaults.standardUserDefaults];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(updateClouds) name:LWSettingsAppearanceDidChangeNotification object:self.preferences.defaults];
    [self registerForTraitChanges:UITraitCollection.systemTraitsAffectingColorAppearance withAction:@selector(updateButtonColors)];
    self.badge = LWStateBadge.new;
    self.badge.translatesAutoresizingMaskIntoConstraints = NO;
    /// The bar would otherwise stretch the capsule to its own button height.
    [self.badge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisVertical];
    [self.badge setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    UIBarButtonItem *state = [[UIBarButtonItem alloc] initWithCustomView:self.badge];
    if (@available(iOS 26.0, *)) state.hidesSharedBackground = YES;
    self.navigationItem.rightBarButtonItem = state;
    /// Content passes behind the system bars. The safe area insets keep both ends reachable.
    UIScrollView *scroll = UIScrollView.new;
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    [self.view addSubview:scroll];
    [self setContentScrollView:scroll forEdge:NSDirectionalRectEdgeTop | NSDirectionalRectEdgeBottom];
    /// The cover sits centered in its own row, while text uses the entire available width.
    UIView *artRow = UIView.new;
    self.cover = LWPodcastCover.new;
    self.cover.translatesAutoresizingMaskIntoConstraints = NO;
    [artRow addSubview:self.cover];
    __weak typeof(self) weakSelf = self;
    self.cover.artwork.imageChanged = ^(UIImage *image) {
        weakSelf.coverColors = [LWCoverClouds colorsForCover:image];
        [weakSelf updateClouds];
    };
    /// A rounded, bold title distinguishes the podcast from its creator in mockup 06.
    UIFontDescriptor *descriptor = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleTitle1] fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    self.name = LWSelectableText([UIFont fontWithDescriptor:[descriptor fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0], UIColor.labelColor);
    self.name.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.creator = LWSelectableText([UIFont preferredFontForTextStyle:UIFontTextStyleBody], LWCoverClouds.secondaryTextColor);
    self.audience = UILabel.new;
    self.audience.adjustsFontForContentSizeCategory = YES;
    self.audience.textColor = LWCoverClouds.secondaryTextColor;
    self.audience.textAlignment = NSTextAlignmentCenter;
    self.audience.font = self.creator.font;
    self.audience.numberOfLines = 0;
    self.actions = UIStackView.new;
    self.actions.spacing = LWLinkGap;
    self.actions.alignment = UIStackViewAlignmentCenter;
    self.retry = [LWCatalogMessageView retryButtonWithTarget:self action:@selector(retrySave)];
    self.retry.hidden = YES;
    /// Center the thumb by itself or alongside playback, without stretching the circular target.
    UIStackView *controls = [[UIStackView alloc] initWithArrangedSubviews:@[self.actions]];
    controls.axis = UILayoutConstraintAxisVertical;
    controls.alignment = UIStackViewAlignmentCenter;
    self.summary = LWSelectableText(self.creator.font, UIColor.labelColor);
    self.links = UIStackView.new;
    self.links.axis = UILayoutConstraintAxisVertical;
    self.lastActivity = LWLastActivityRow.new;
    self.activitySeparator = self.separator;
    UIStackView *rows = [[UIStackView alloc] initWithArrangedSubviews:@[self.links, self.activitySeparator, self.lastActivity]];
    rows.axis = UILayoutConstraintAxisVertical;
    rows.translatesAutoresizingMaskIntoConstraints = NO;
    self.linkPanel = UIVisualEffectView.new;
    if (@available(iOS 26.0, *)) {
        self.linkPanel.effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        self.linkPanel.cornerConfiguration = [UICornerConfiguration configurationWithUniformRadius:[UICornerRadius fixedRadius:LWLinkRadius]];
    } else {
        self.linkPanel.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial];
        self.linkPanel.layer.cornerRadius = LWLinkRadius;
        self.linkPanel.layer.cornerCurve = kCACornerCurveContinuous;
        self.linkPanel.clipsToBounds = YES;
    }
    [self.linkPanel.contentView addSubview:rows];
    /// Consecutive metadata fields collapse naturally if the creator is absent.
    UIStackView *fields = [[UIStackView alloc] initWithArrangedSubviews:@[self.name, self.creator, self.audience]];
    fields.axis = UILayoutConstraintAxisVertical;
    fields.spacing = LWFieldGap;
    /// Hidden groups occupy no space, including when a live show goes offline.
    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[artRow, fields, controls, self.retry, self.summary, self.linkPanel]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = LWSectionGap;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:content];
    /// The content guide defines scroll extent. The frame guide fixes line wrapping.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.clouds.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.clouds.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.clouds.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.clouds.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [content.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:LWDetailInset],
        [content.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-LWDetailInset],
        [content.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor constant:LWDetailInset],
        [content.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-LWDetailInset],
        [content.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-2 * LWDetailInset],
        [rows.topAnchor constraintEqualToAnchor:self.linkPanel.contentView.topAnchor],
        [rows.bottomAnchor constraintEqualToAnchor:self.linkPanel.contentView.bottomAnchor],
        [rows.leadingAnchor constraintEqualToAnchor:self.linkPanel.contentView.leadingAnchor],
        [rows.trailingAnchor constraintEqualToAnchor:self.linkPanel.contentView.trailingAnchor],
        [self.cover.centerXAnchor constraintEqualToAnchor:artRow.centerXAnchor],
        [self.cover.topAnchor constraintEqualToAnchor:artRow.topAnchor],
        [self.cover.bottomAnchor constraintEqualToAnchor:artRow.bottomAnchor],
        [self.cover.widthAnchor constraintEqualToConstant:LWDetailEdge],
        [self.cover.heightAnchor constraintEqualToAnchor:self.cover.widthAnchor]
    ]];
}

/// Follows both the cover and the player color setting.
- (void)updateClouds {
    self.clouds.colors = self.preferences.playerColor == LWSettingsPlayerColorDynamic ? self.coverColors : nil;
    [self updateButtonColors];
}

/// Both buttons get the color the player would have for this podcast, whatever is playing meanwhile.
- (void)updateButtonColors {
    if (!self.actions.arrangedSubviews.count) return;
    UIColor *foreground = nil;
    UIColor *surface = [LWPlayerPanel surfaceForCover:self.cover.artwork.image preferences:self.preferences
                                               traits:self.traitCollection foreground:&foreground];
    for (UIButton *button in self.actions.arrangedSubviews) {
        UIButtonConfiguration *config = button.configuration;
        UIVisualEffectView *glass = (UIVisualEffectView *)config.background.customView;
        if ([button.tintColor isEqual:surface] && [config.baseForegroundColor isEqual:foreground]) continue;
        if (button.window) LWCrossfade(button);
        /// The tint only records the applied surface, because glass has no readable color.
        button.tintColor = surface;
        config.baseForegroundColor = foreground;
        config.baseBackgroundColor = glass ? UIColor.clearColor : surface;
        glass.effect = [LWPlayerPanel glassForSurface:surface];
        button.configuration = config;
    }
}

/// Returns the capsule shared by both buttons, with the mini player's glass from iOS 26 on.
- (UIButtonConfiguration *)actionConfiguration {
    UIButtonConfiguration *config = UIButtonConfiguration.filledButtonConfiguration;
    config.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
    if (@available(iOS 26.0, *)) {
        UIVisualEffectView *glass = UIVisualEffectView.new;
        glass.cornerConfiguration = UICornerConfiguration.capsuleConfiguration;
        glass.userInteractionEnabled = NO;
        config.background.customView = glass;
    }
    return config;
}

/**
 Uses the native link action for activation and announces the destination as a link.
 @param link Public web action supplied by the current channel.
 @returns A full-width row with a trailing external navigation indicator.
 */
- (UIButton *)rowForLink:(UIAction *)link {
    /// The arrow is decorative and never a separate target.
    UIButton *row = [UIButton buttonWithConfiguration:LWRowConfiguration() primaryAction:link];
    row.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeading;
    row.accessibilityTraits = UIAccessibilityTraitLink;
    row.titleLabel.numberOfLines = 0;
    /// A trailing indicator makes the external destination visible without repeating the URL.
    UIImageView *arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.right"]];
    arrow.translatesAutoresizingMaskIntoConstraints = NO;
    arrow.tintColor = LWCoverClouds.secondaryTextColor;
    [row addSubview:arrow];
    [NSLayoutConstraint activateConstraints:@[
        [row.heightAnchor constraintGreaterThanOrEqualToConstant:LWLinkHeight],
        [arrow.centerYAnchor constraintEqualToAnchor:row.centerYAnchor],
        [arrow.trailingAnchor constraintEqualToAnchor:row.trailingAnchor constant:-LWSectionGap]
    ]];
    return row;
}

/// Retry the original choice without toggling it a second time.
- (void)retrySave {
    [self.favorites retry];
}

/// Resolve the current selection at tap time, even after an update from another surface.
- (void)toggleFavorite {
    [self.favorites toggleChannel:self.channel];
}

/// Returns a circular thumb, filled for a followed podcast.
- (UIButton *)followButton {
    UIButtonConfiguration *config = self.actionConfiguration;
    config.contentInsets = NSDirectionalEdgeInsetsZero;
    /// The action carries no visible text. VoiceOver announces the next operation.
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [button addTarget:self action:@selector(toggleFavorite) forControlEvents:UIControlEventTouchUpInside];
    [LWPodcastCover configureThumb:button favorite:self.followed];
    [button.widthAnchor constraintEqualToConstant:LWFollowEdge].active = YES;
    [button.heightAnchor constraintEqualToAnchor:button.widthAnchor].active = YES;
    return button;
}

- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite listen:(LWPodcastActionProvider)listen favorites:(LWPodcastFavorites *)favorites {
    self.channel = channel;
    self.channelID = channel.channelId;
    [self loadViewIfNeeded];
    /// A changed field can alter the height of every row below it. A count alone stays local.
    NSString *audience = channel.audienceText;
    NSString *day = [channel lastActivityDayWithLocale:LWAppLanguage.locale];
    BOOL dayChanged = self.lastActivity.hidden != !day || (day && ![self.lastActivity.day isEqualToString:day]);
    /// The player can already know that this otherwise live catalog entry is unavailable.
    UIAction *playback = channel.isLive && listen ? listen(channel) : nil;
    BOOL fetched = self.actionSource != channel.parseObject || self.playbackSource != channel.playbackChannel.parseObject;
    BOOL newActions = !self.actionSource || self.favorites != favorites || self.offersPlayback != (playback != nil);
    NSArray<UIAction *> *links = fetched ? channel.podcastLinks : nil;
    NSArray<NSString *> *linkTitles = fetched ? [links valueForKey:@"title"] : self.linkTitles;
    self.favorites = favorites;
    BOOL hideRetry = !favorites.saveError;
    if (newActions || dayChanged || ![self.linkTitles isEqual:linkTitles] || self.retry.hidden != hideRetry || ![self.name.text isEqual:channel.podcastTitle] || ![self.creator.text isEqual:channel.podcastCreator ?: @""] ||
        ![self.summary.text isEqual:channel.podcastSummary ?: @""]) {
        LWCrossfade(self.view);
    } else if (![self.audience.text isEqual:audience]) {
        LWCrossfade(self.audience);
    }
    self.cover.artwork.pixelLimit = [LWArtworkView pixelsForEdge:LWDetailEdge scale:self.artworkScale ?: self.traitCollection.displayScale];
    self.cover.artwork.revision = self.artworkRevision;
    [self.cover.artwork showArtworkForChannel:channel];
    [self.badge showChannel:channel];
    LWUpdateText(self.name, channel.podcastTitle);
    LWUpdateText(self.creator, channel.podcastCreator);
    LWUpdateText(self.summary, channel.podcastSummary);
    self.audience.text = audience;
    self.retry.hidden = hideRetry;
    BOOL thumbChanged = self.followed != favorite;
    self.followed = favorite;
    if (newActions) {
        [self rebuildActions:playback];
    } else {
        /// Only the thumb shows the subscription. The listen button beside it must not flicker.
        if (thumbChanged && self.thumb) {
            LWCrossfade(self.thumb);
            [LWPodcastCover configureThumb:self.thumb favorite:favorite];
        }
        if (fetched && self.playback) {
            [self.listenButton removeAction:self.playback forControlEvents:UIControlEventPrimaryActionTriggered];
            [self.listenButton addAction:playback forControlEvents:UIControlEventPrimaryActionTriggered];
            self.playback = playback;
        }
    }
    if (fetched) {
        self.actionSource = channel.parseObject;
        self.playbackSource = channel.playbackChannel.parseObject;
        self.linkTitles = linkTitles;
        [self rebuildLinks:links];
    }
    if (day) self.lastActivity.day = day;
    self.lastActivity.hidden = !day;
    self.links.hidden = !self.links.arrangedSubviews.count;
    self.activitySeparator.hidden = self.lastActivity.hidden || self.links.hidden;
    self.linkPanel.hidden = self.lastActivity.hidden && self.links.hidden;
}

/**
 Replaces both buttons after one of them appeared or disappeared.
 @param playback Action of the listen button, or `nil` without a playable stream.
 */
- (void)rebuildActions:(UIAction *)playback {
    for (UIView *view in self.actions.arrangedSubviews) [view removeFromSuperview];
    self.offersPlayback = playback != nil;
    self.playback = playback;
    self.listenButton = self.thumb = nil;
    if (playback) {
        /// Both actions share the same target height.
        UIButtonConfiguration *config = self.actionConfiguration;
        config.imagePadding = LWSectionGap;
        config.titleLineBreakMode = NSLineBreakByWordWrapping;
        /// The title can wrap when the preferred text size needs more than the available width.
        UIButton *listenButton = [UIButton buttonWithConfiguration:config primaryAction:playback];
        NSLayoutConstraint *width = [listenButton.widthAnchor constraintEqualToConstant:LWListenWidth];
        width.priority = UILayoutPriorityDefaultHigh;
        width.active = YES;
        [listenButton.heightAnchor constraintGreaterThanOrEqualToConstant:LWFollowEdge].active = YES;
        [self.actions addArrangedSubview:listenButton];
        self.listenButton = listenButton;
    }
    if (self.favorites) {
        self.thumb = self.followButton;
        [self.actions addArrangedSubview:self.thumb];
    }
    [self updateButtonColors];
    self.actions.hidden = self.actions.superview.hidden = !self.actions.arrangedSubviews.count;
}

/// Uses a physical pixel for the divider on all display scales.
- (UIView *)separator {
    UIView *separator = UIView.new;
    separator.backgroundColor = UIColor.separatorColor;
    [separator.heightAnchor constraintEqualToConstant:1 / MAX(1, self.traitCollection.displayScale)].active = YES;
    return separator;
}

/**
 Fills the group with the destinations of the fetched podcast.
 @param links Web actions in display order, possibly none.
 */
- (void)rebuildLinks:(NSArray<UIAction *> *)links {
    for (UIView *view in self.links.arrangedSubviews) [view removeFromSuperview];
    for (UIAction *link in links) {
        if (self.links.arrangedSubviews.count) [self.links addArrangedSubview:self.separator];
        [self.links addArrangedSubview:[self rowForLink:link]];
    }
}

@end
