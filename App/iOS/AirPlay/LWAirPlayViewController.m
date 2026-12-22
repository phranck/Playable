#import "LWAirPlayViewController.h"
#import "LWAirPlayDestination.h"
#import "LWAirPlayReceiver.h"
#import "LWArtworkView.h"
#import "LWCatalogViewController.h"
#import "LWLivePlayer.h"
#import "LWPlayerPanel.h"
#import "LWPodcastPresentation.h"
#import "LWSettingsUI.h"

/// Cover edge in mockups 27 to 30.
static const CGFloat LWSheetCover = 81;
/// Space around the cover and its title.
static const CGFloat LWSheetGap = 16;
/// Rounds the small cover like the one in the mini player.
static const CGFloat LWSheetCoverRadius = 5;
/// Gap between two speaker cards.
static const CGFloat LWCardGap = 8;
/// Space above a section title.
static const CGFloat LWTitleGap = 26;
/// Space above the title of the group volume.
static const CGFloat LWGroupGap = 12;
/// The group volume slides in at the pace of a system sheet.
static const NSTimeInterval LWGroupDuration = 0.3;

/// Section above the speakers. It also holds their rows while none of them is in use.
static NSString *const LWSpeakerSection = @"speakers";
/// Row and section for this iPhone.
static NSString *const LWPhoneItem = @"phone";
/// Row that opens the app's page in Settings.
static NSString *const LWSettingsItem = @"settings";
/// Row that starts a failed search again.
static NSString *const LWRetryItem = @"retry";
/// Prefix of a speaker's row, followed by its identifier.
static NSString *const LWReceiverPrefix = @"receiver:";
/// Prefix of a slider row, followed by the speaker's identifier.
static NSString *const LWVolumePrefix = @"volume:";
/// Prefix of a message about the search, followed by its state.
static NSString *const LWStatusPrefix = @"status:";

/// Every text on this page lives in the same catalog.
#define LWAirPlayText(key, comment) NSLocalizedStringFromTableInBundle(key, @"AirPlay", [NSBundle bundleForClass:LWAirPlayDestination.class], comment)

/**
 Builds the slider used for one speaker and for the group.
 @param target Receives both actions.
 @param action Called while the level changes.
 @param ended Called when the finger lifts.
 */
static UISlider *LWVolumeSlider(id target, SEL action, SEL ended) {
    UISlider *slider = UISlider.new;
    slider.minimumValueImage = [UIImage systemImageNamed:@"speaker.fill"];
    slider.maximumValueImage = [UIImage systemImageNamed:@"speaker.wave.3.fill"];
    slider.tintColor = UIColor.labelColor;
    slider.minimumTrackTintColor = UIColor.labelColor;
    slider.thumbTintColor = UIColor.labelColor;
    slider.translatesAutoresizingMaskIntoConstraints = NO;
    [slider addTarget:target action:action forControlEvents:UIControlEventValueChanged];
    [slider addTarget:target action:ended forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];
    [slider.heightAnchor constraintGreaterThanOrEqualToConstant:LWSettingsRowHeight].active = YES;
    return slider;
}

/// A cell remembers its row so a change can update it in place.
@interface LWAirPlayCell : UITableViewCell
/// Identifier of the row currently shown.
@property (nonatomic, copy) NSString *item;
/// Mark shown at the trailing edge, initially `nil`. Only a change of it dissolves the row.
@property (nonatomic, copy, nullable) NSString *mark;
/// Exists only in slider rows.
@property (nonatomic, strong, nullable) UISlider *slider;
@end

@implementation LWAirPlayCell

/// Build the slider once. A drag must survive every update of the page.
- (void)installSliderWithTarget:(id)target action:(SEL)action ended:(SEL)ended {
    if (self.slider) return;
    UISlider *slider = LWVolumeSlider(target, action, ended);
    [self.contentView addSubview:slider];
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    /// Sliders lie on the page, not on a card.
    self.backgroundConfiguration = UIBackgroundConfiguration.clearConfiguration;
    UILayoutGuide *margins = self.contentView.layoutMarginsGuide;
    [NSLayoutConstraint activateConstraints:@[
        [slider.leadingAnchor constraintEqualToAnchor:margins.leadingAnchor],
        [slider.trailingAnchor constraintEqualToAnchor:margins.trailingAnchor],
        [slider.topAnchor constraintEqualToAnchor:self.contentView.topAnchor],
        [slider.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor]
    ]];
    self.slider = slider;
}
@end

/// Reads every state from the destination and keeps none of its own.
@interface LWAirPlayViewController () <UITableViewDelegate>
/// Owns the destination, which outlives this page.
@property (nonatomic, strong) LWLivePlayer *player;
/// Fills the page and scrolls behind the group volume.
@property (nonatomic, strong) UITableView *tableView;
/// Stays at the bottom edge. Hidden unless several speakers play.
@property (nonatomic, strong) UIVisualEffectView *groupBar;
/// Title and slider inside `groupBar`. Its height is what the list keeps free.
@property (nonatomic, strong) UIStackView *groupContent;
/// Moves every connected speaker.
@property (nonatomic, strong) UISlider *groupSlider;
/// Animates speakers and sliders as they come and go.
@property (nonatomic, strong) UITableViewDiffableDataSource<NSString *, NSString *> *rows;
/// Shares the decoded cover with the player.
@property (nonatomic, strong) LWArtworkView *cover;
/// Title of the current podcast.
@property (nonatomic, strong) UILabel *name;
/// Last podcast shown, initially `nil`.
@property (nonatomic, copy, nullable) NSString *identifier;
@end

@implementation LWAirPlayViewController

- (instancetype)initWithPlayer:(LWLivePlayer *)player {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _player = player;
    self.title = LWAirPlayText(@"AirPlay", @"Title of the output page and its messages");
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemClose
                                                                                           target:self action:@selector(close)];
    return self;
}

- (UINavigationController *)airPlaySheet {
    UINavigationController *sheet = [[UINavigationController alloc] initWithRootViewController:self];
    sheet.modalPresentationStyle = UIModalPresentationPageSheet;
    sheet.sheetPresentationController.prefersGrabberVisible = YES;
    return sheet;
}

- (void)close {
    [self dismissViewControllerAnimated:LWMotionForView(self.view) != LWViewMotionNone completion:nil];
}

- (LWAirPlayDestination *)destination { return self.player.airPlay; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];
    [self setContentScrollView:self.tableView forEdge:NSDirectionalRectEdgeTop];
    [self installHeader];
    [self installGroupBar];
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = LWSettingsRowHeight;
    self.tableView.sectionFooterHeight = 0;
    [self.tableView registerClass:LWAirPlayCell.class forCellReuseIdentifier:LWReceiverPrefix];
    [self.tableView registerClass:LWAirPlayCell.class forCellReuseIdentifier:LWVolumePrefix];
    __weak typeof(self) weakSelf = self;
    self.rows = [[UITableViewDiffableDataSource alloc] initWithTableView:self.tableView cellProvider:^(UITableView *table, NSIndexPath *path, NSString *item) {
        NSString *kind = [item hasPrefix:LWVolumePrefix] ? LWVolumePrefix : LWReceiverPrefix;
        LWAirPlayCell *cell = [table dequeueReusableCellWithIdentifier:kind forIndexPath:path];
        cell.item = item;
        cell.mark = nil;
        [weakSelf updateCell:cell];
        return cell;
    }];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refresh) name:LWAirPlayDestinationDidChangeNotification object:self.destination];
    [center addObserver:self selector:@selector(refreshPodcast) name:LWPlaybackDidChangeNotification object:self.player];
    [self refreshPodcast];
    [self refresh];
}

/// The search starts here and nowhere else, so iOS asks for local network access only on this page.
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    __weak typeof(self) weakSelf = self;
    self.destination.failureHandler = ^(LWAirPlayFailure failure, NSString *name) { [weakSelf showFailure:failure name:name]; };
    /// Access can be granted in the system prompt or in Settings. Both make the app active again.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(retrySearch) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self.destination startDiscovery];
}

/// A canceled swipe reports only the start of the disappearance, so the search ends here.
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [NSNotificationCenter.defaultCenter removeObserver:self name:UIApplicationDidBecomeActiveNotification object:nil];
    self.destination.failureHandler = nil;
    [self.destination stopDiscovery];
}

/// A running search ignores this. Only a refused or failed one starts again.
- (void)retrySearch { [self.destination startDiscovery]; }

// MARK: - Podcast

/// Cover and title identify what is about to change its speakers.
- (void)installHeader {
    UIView *header = UIView.new;
    self.cover = LWArtworkView.new;
    self.cover.clipsToBounds = YES;
    self.cover.layer.cornerRadius = LWSheetCoverRadius;
    self.cover.layer.cornerCurve = kCACornerCurveContinuous;
    self.name = UILabel.new;
    UIFontDescriptor *heading = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleTitle2] fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    self.name.font = [UIFont fontWithDescriptor:[heading fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0];
    self.name.adjustsFontForContentSizeCategory = YES;
    self.name.numberOfLines = 0;
    self.name.textAlignment = NSTextAlignmentCenter;
    self.name.accessibilityTraits |= UIAccessibilityTraitHeader;
    [header addSubview:self.cover];
    [header addSubview:self.name];
    self.tableView.tableHeaderView = header;
}

- (void)refreshPodcast {
    LWChannel *channel = self.player.currentChannel;
    if (!channel) return;
    BOOL changed = ![self.identifier isEqual:channel.channelId];
    if (changed || self.cover.revision != self.player.artworkRevision) {
        self.identifier = channel.channelId;
        self.cover.revision = self.player.artworkRevision;
        /// The player has decoded this size already.
        self.cover.pixelLimit = [LWArtworkView pixelsForEdge:LWPlayerPanel.coverEdge scale:self.traitCollection.displayScale];
        if (changed) LWCrossfade(self.cover);
        [self.cover showArtworkForChannel:channel];
    }
    if ([self.name.text isEqual:channel.podcastTitle]) return;
    LWCrossfade(self.name);
    self.name.text = channel.podcastTitle;
    [self.view setNeedsLayout];
}

/// A table header keeps its frame until it is assigned again.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *header = self.tableView.tableHeaderView;
    CGFloat width = self.tableView.bounds.size.width;
    CGFloat content = MAX(1, width - 2 * LWSheetGap);
    CGFloat title = ceil([self.name sizeThatFits:CGSizeMake(content, CGFLOAT_MAX)].height);
    CGFloat height = LWSheetGap + LWSheetCover + LWSheetGap + title + LWSheetGap;
    self.cover.frame = CGRectMake((width - LWSheetCover) / 2, LWSheetGap, LWSheetCover, LWSheetCover);
    self.name.frame = CGRectMake(LWSheetGap, CGRectGetMaxY(self.cover.frame) + LWSheetGap, content, title);
    /// Rotation and text size change the height of the group volume.
    [self reserveGroupSpace];
    if (header.frame.size.width == width && header.frame.size.height == height) return;
    header.frame = CGRectMake(0, 0, width, height);
    self.tableView.tableHeaderView = header;
}

// MARK: - Rows

/// Each speaker has a card of its own from the start, so selecting one only adds its slider below.
- (NSDiffableDataSourceSnapshot<NSString *, NSString *> *)snapshot {
    LWAirPlayDestination *destination = self.destination;
    NSArray<LWAirPlayReceiver *> *receivers = destination.receivers;
    NSDiffableDataSourceSnapshot<NSString *, NSString *> *snapshot = NSDiffableDataSourceSnapshot.new;
    [snapshot appendSectionsWithIdentifiers:@[LWPhoneItem, LWSpeakerSection]];
    [snapshot appendItemsWithIdentifiers:@[LWPhoneItem] intoSectionWithIdentifier:LWPhoneItem];
    for (LWAirPlayReceiver *receiver in receivers) {
        NSString *item = [LWReceiverPrefix stringByAppendingString:receiver.identifier];
        [snapshot appendSectionsWithIdentifiers:@[item]];
        [snapshot appendItemsWithIdentifiers:@[item] intoSectionWithIdentifier:item];
        if ([destination.selected containsObject:receiver]) {
            /// Its own section keeps the card above it closed.
            NSString *volume = [LWVolumePrefix stringByAppendingString:receiver.identifier];
            [snapshot appendSectionsWithIdentifiers:@[volume]];
            [snapshot appendItemsWithIdentifiers:@[volume] intoSectionWithIdentifier:volume];
        }
    }
    NSArray<NSString *> *status = [self statusItems];
    if (status.count) {
        if (receivers.count) [snapshot appendSectionsWithIdentifiers:@[LWStatusPrefix]];
        [snapshot appendItemsWithIdentifiers:status intoSectionWithIdentifier:receivers.count ? LWStatusPrefix : LWSpeakerSection];
    }
    return snapshot;
}

/// Speakers still in use make an empty search unremarkable. A refusal always needs an answer.
- (NSArray<NSString *> *)statusItems {
    LWAirPlaySearch search = self.destination.search;
    NSString *message = [LWStatusPrefix stringByAppendingFormat:@"%ld", (long)search];
    switch (search) {
        case LWAirPlaySearchRunning:
        case LWAirPlaySearchEmpty:  return self.destination.receivers.count ? @[] : @[message];
        case LWAirPlaySearchDenied: return @[message, LWSettingsItem];
        case LWAirPlaySearchFailed: return @[message, LWRetryItem];
        case LWAirPlaySearchIdle:
        case LWAirPlaySearchFound:  return @[];
    }
}

- (void)refresh {
    NSDiffableDataSourceSnapshot *current = self.rows.snapshot, *next = self.snapshot;
    BOOL moved = ![current.sectionIdentifiers isEqual:next.sectionIdentifiers] || ![current.itemIdentifiers isEqual:next.itemIdentifiers];
    if (moved) {
        LWViewMotion motion = LWMotionForView(self.tableView);
        if (motion == LWViewMotionFade) LWCrossfade(self.tableView);
        [self.rows applySnapshot:next animatingDifferences:motion == LWViewMotionMove];
    }
    /// Update in place. Reloading a row would interrupt a drag and move the VoiceOver focus.
    for (LWAirPlayCell *cell in self.tableView.visibleCells) [self updateCell:cell];
    [self refreshGroupBar];
}

- (LWAirPlayReceiver *)receiverForItem:(NSString *)item prefix:(NSString *)prefix {
    if (![item hasPrefix:prefix]) return nil;
    NSString *identifier = [item substringFromIndex:prefix.length];
    for (LWAirPlayReceiver *receiver in self.destination.receivers) if ([receiver.identifier isEqualToString:identifier]) return receiver;
    return nil;
}

/// A row on its way out keeps its last content until the animation ends.
- (void)updateCell:(LWAirPlayCell *)cell {
    LWAirPlayDestination *destination = self.destination;
    if ([cell.item hasPrefix:LWVolumePrefix]) {
        [self updateVolumeCell:cell];
    } else if ([cell.item isEqualToString:LWPhoneItem]) {
        [self updateCell:cell title:LWAirPlayText(@"This iPhone", @"Output row for the phone's own sound") detail:nil symbol:@"iphone"
                    mark:destination.isActive ? @"circle" : @"checkmark"];
    } else if ([cell.item hasPrefix:LWReceiverPrefix]) {
        LWAirPlayReceiver *receiver = [self receiverForItem:cell.item prefix:LWReceiverPrefix];
        if (!receiver) return;
        BOOL pending = [destination.pending isEqual:receiver], selected = [destination.selected containsObject:receiver];
        [self updateCell:cell title:receiver.name detail:[destination productNameForReceiver:receiver] symbol:receiver.symbolName
                    mark:pending ? @"" : selected ? @"checkmark" : @"circle"];
        cell.accessibilityValue = !pending ? nil : selected ? LWAirPlayText(@"Disconnecting…", @"A speaker is leaving the group")
                                                            : LWAirPlayText(@"Connecting…", @"A speaker is being connected");
        if (destination.pending && !pending) cell.accessibilityTraits |= UIAccessibilityTraitNotEnabled;
    } else {
        [self updateStatusCell:cell];
    }
}

/**
 Shows an output with its state at the trailing edge.
 @param cell Row to update.
 @param title Name of the output.
 @param detail What the output is, below its name.
 @param symbol SF Symbol of the output.
 @param mark SF Symbol of the state. An empty string stands for a spinner.
 */
- (void)updateCell:(LWAirPlayCell *)cell title:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol mark:(NSString *)mark {
    [self setTitle:title detail:detail symbol:symbol inCell:cell];
    cell.accessibilityTraits = UIAccessibilityTraitButton | ([mark isEqualToString:@"checkmark"] ? UIAccessibilityTraitSelected : 0);
    if ([cell.mark isEqualToString:mark]) return;
    if (cell.mark) LWCrossfade(cell);
    cell.mark = mark;
    if (mark.length) {
        UIImageView *image = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:mark]];
        image.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithTextStyle:UIFontTextStyleBody];
        image.tintColor = [mark isEqualToString:@"checkmark"] ? UIColor.labelColor : UIColor.secondaryLabelColor;
        [image sizeToFit];
        cell.accessoryView = image;
    } else {
        cell.accessoryView = [self spinner];
    }
}

- (UIActivityIndicatorView *)spinner {
    UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    [spinner startAnimating];
    return spinner;
}

/// Matches the rows on the settings pages, with an optional second line.
- (void)setTitle:(NSString *)title detail:(NSString *)detail symbol:(NSString *)symbol inCell:(LWAirPlayCell *)cell {
    UIListContentConfiguration *content = UIListContentConfiguration.subtitleCellConfiguration;
    content.text = title;
    content.secondaryText = detail;
    content.secondaryTextProperties.color = UIColor.secondaryLabelColor;
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.numberOfLines = 0;
    content.textToSecondaryTextVerticalPadding = 4;
    /// The larger inset gives a single line the height of a settings row.
    CGFloat inset = MAX(0, (LWSettingsRowHeight - content.textProperties.font.lineHeight) / 2);
    content.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(inset, content.directionalLayoutMargins.leading, inset, content.directionalLayoutMargins.trailing);
    if (symbol) content.image = [UIImage systemImageNamed:symbol];
    content.imageProperties.tintColor = UIColor.labelColor;
    if (![cell.contentConfiguration isEqual:content]) cell.contentConfiguration = content;
}

- (void)updateStatusCell:(LWAirPlayCell *)cell {
    if (cell.mark) cell.accessoryView = nil;
    cell.mark = nil;
    cell.accessibilityValue = nil;
    if ([cell.item isEqualToString:LWSettingsItem] || [cell.item isEqualToString:LWRetryItem]) {
        BOOL settings = [cell.item isEqualToString:LWSettingsItem];
        [self setTitle:settings ? LWAirPlayText(@"Open Settings", @"Leads to the local network permission") : LWAirPlayText(@"Search Again", @"Restarts a failed speaker search")
                detail:nil symbol:settings ? @"gear" : @"arrow.clockwise" inCell:cell];
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.accessoryView = nil;
        cell.accessibilityTraits = UIAccessibilityTraitButton;
        return;
    }
    NSString *title = nil, *detail = nil;
    LWAirPlaySearch search = [cell.item substringFromIndex:LWStatusPrefix.length].integerValue;
    switch (search) {
        case LWAirPlaySearchRunning:
            title = LWAirPlayText(@"Searching for speakers…", @"Speaker search in progress");
            break;
        case LWAirPlaySearchEmpty:
            title = LWAirPlayText(@"No speakers found", @"Speaker search without a result");
            detail = LWAirPlayText(@"Speakers appear here when they are turned on and on the same Wi-Fi.", @"Explains an empty speaker list");
            break;
        case LWAirPlaySearchDenied:
            title = LWAirPlayText(@"No access to the local network", @"iOS withholds the local network");
            detail = LWAirPlayText(@"Allow “Local Network” for Playable in Settings to see your speakers.", @"Explains how to allow local network access");
            break;
        case LWAirPlaySearchFailed:
            title = LWAirPlayText(@"The search for speakers failed.", @"Speaker search ended with an error");
            break;
        case LWAirPlaySearchIdle:
        case LWAirPlaySearchFound:
            return;
    }
    [self setTitle:title detail:detail symbol:nil inCell:cell];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.accessibilityTraits = UIAccessibilityTraitStaticText;
    if (search != LWAirPlaySearchRunning) cell.accessoryView = nil;
    else if (!cell.accessoryView) cell.accessoryView = [self spinner];
}

// MARK: - Volume

/// A slider on its way out keeps its last level until the animation ends.
- (void)updateVolumeCell:(LWAirPlayCell *)cell {
    [cell installSliderWithTarget:self action:@selector(changeVolume:) ended:@selector(refresh)];
    LWAirPlayReceiver *receiver = [self receiverForItem:cell.item prefix:LWVolumePrefix];
    if (!receiver) return;
    cell.slider.accessibilityLabel = [NSString localizedStringWithFormat:LWAirPlayText(@"Volume of %@", @"Slider for one speaker"), receiver.name];
    [self updateSlider:cell.slider identifier:receiver.identifier];
}

/**
 Follows the confirmed level unless a finger or an unanswered request is ahead of it.
 @param slider Slider to update.
 @param identifier Speaker it belongs to. `nil` stands for the group.
 */
- (void)updateSlider:(UISlider *)slider identifier:(NSString *)identifier {
    NSNumber *level = [self.destination volumeForIdentifier:identifier];
    if (slider.enabled != (level != nil)) LWCrossfade(slider);
    slider.enabled = level != nil;
    slider.accessibilityValue = level ? nil : LWAirPlayText(@"Not available", @"The speaker does not report its volume");
    if (slider.tracking || [self.destination isAdjustingIdentifier:identifier]) return;
    [slider setValue:level.floatValue animated:LWMotionForView(slider) == LWViewMotionMove];
}

- (void)changeVolume:(UISlider *)slider {
    for (LWAirPlayCell *cell in self.tableView.visibleCells) {
        if (cell.slider == slider) [self.destination setVolume:slider.value forIdentifier:[cell.item substringFromIndex:LWVolumePrefix.length]];
    }
}

- (void)changeGroupVolume:(UISlider *)slider { [self.destination setVolume:slider.value forIdentifier:nil]; }

// MARK: - Group volume

/// The bar hangs below the safe area. Raising the safe area by its height brings it in and shortens the list.
- (void)installGroupBar {
    self.groupBar = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
    self.groupBar.translatesAutoresizingMaskIntoConstraints = NO;
    self.groupBar.hidden = YES;
    UILabel *title = UILabel.new;
    title.text = LWAirPlayText(@"Group Volume", @"Header and slider for all connected speakers");
    title.font = [self titleFont];
    title.textColor = UIColor.secondaryLabelColor;
    title.adjustsFontForContentSizeCategory = YES;
    title.numberOfLines = 0;
    /// The slider carries the same text.
    title.isAccessibilityElement = NO;
    self.groupSlider = LWVolumeSlider(self, @selector(changeGroupVolume:), @selector(refresh));
    self.groupSlider.accessibilityLabel = title.text;
    self.groupContent = [[UIStackView alloc] initWithArrangedSubviews:@[title, self.groupSlider]];
    self.groupContent.axis = UILayoutConstraintAxisVertical;
    self.groupContent.layoutMarginsRelativeArrangement = YES;
    self.groupContent.insetsLayoutMarginsFromSafeArea = NO;
    self.groupContent.directionalLayoutMargins = NSDirectionalEdgeInsetsMake(LWGroupGap, 0, 0, 0);
    self.groupContent.translatesAutoresizingMaskIntoConstraints = NO;
    [self.groupBar.contentView addSubview:self.groupContent];
    [self.view addSubview:self.groupBar];
    /// Twice the page margin lines the slider up with those in the list.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.groupBar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.groupBar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.groupBar.topAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [self.groupBar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [self.groupContent.topAnchor constraintEqualToAnchor:self.groupBar.contentView.topAnchor],
        [self.groupContent.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:2 * LWSheetGap],
        [self.groupContent.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-2 * LWSheetGap]
    ]];
}

- (UIFont *)titleFont {
    UIFontDescriptor *font = [UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleSubheadline];
    return [UIFont fontWithDescriptor:[font fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0];
}

- (BOOL)showsGroupBar { return self.destination.selected.count > 1; }

/// Keeps the last row reachable above the bar.
- (void)reserveGroupSpace {
    CGFloat width = MAX(1, self.view.safeAreaLayoutGuide.layoutFrame.size.width - 4 * LWSheetGap);
    CGFloat height = !self.showsGroupBar ? 0 : ceil([self.groupContent systemLayoutSizeFittingSize:CGSizeMake(width, 0)
        withHorizontalFittingPriority:UILayoutPriorityRequired verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height);
    if (self.additionalSafeAreaInsets.bottom != height) self.additionalSafeAreaInsets = UIEdgeInsetsMake(0, 0, height, 0);
}

- (void)refreshGroupBar {
    BOOL shows = self.showsGroupBar;
    if (shows) [self updateSlider:self.groupSlider identifier:nil];
    if (shows == (self.additionalSafeAreaInsets.bottom > 0)) return;
    LWViewMotion motion = LWMotionForView(self.view);
    if (motion != LWViewMotionMove) {
        if (motion == LWViewMotionFade) LWCrossfade(self.view);
        self.groupBar.alpha = 1;
        self.groupBar.hidden = !shows;
        [self reserveGroupSpace];
        return;
    }
    if (self.groupBar.hidden) {
        self.groupBar.alpha = 0;
        self.groupBar.hidden = NO;
        [self.view layoutIfNeeded];
    }
    [UIView animateWithDuration:LWGroupDuration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.groupBar.alpha = shows ? 1 : 0;
        [self reserveGroupSpace];
        [self.view layoutIfNeeded];
    } completion:^(BOOL finished) {
        /// The group may have changed again meanwhile.
        self.groupBar.hidden = !self.showsGroupBar;
    }];
}

// MARK: - Table

- (NSString *)titleForSection:(NSInteger)section {
    NSString *identifier = [self.rows sectionIdentifierForIndex:section];
    if ([identifier isEqualToString:LWSpeakerSection]) return LWAirPlayText(@"AirPlay Speakers", @"Header above the speakers");
    return nil;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    NSString *title = [self titleForSection:section];
    if (!title) return nil;
    UITableViewHeaderFooterView *view = UITableViewHeaderFooterView.new;
    UIListContentConfiguration *content = UIListContentConfiguration.headerConfiguration;
    content.text = title;
    content.textProperties.transform = UIListContentTextTransformNone;
    content.textProperties.font = [self titleFont];
    content.textProperties.numberOfLines = 0;
    NSDirectionalEdgeInsets margins = content.directionalLayoutMargins;
    margins.top = LWTitleGap;
    content.directionalLayoutMargins = margins;
    view.contentConfiguration = content;
    return view;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if ([self titleForSection:section]) return UITableViewAutomaticDimension;
    /// Zero would bring back the default height.
    return [[self.rows sectionIdentifierForIndex:section] hasPrefix:LWVolumePrefix] ? CGFLOAT_MIN : LWCardGap;
}

- (NSIndexPath *)tableView:(UITableView *)tableView willSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *item = [self.rows itemIdentifierForIndexPath:path];
    return [item hasPrefix:LWVolumePrefix] || [item hasPrefix:LWStatusPrefix] ? nil : path;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)path {
    NSString *item = [self.rows itemIdentifierForIndexPath:path];
    [tableView deselectRowAtIndexPath:path animated:LWMotionForView(tableView) != LWViewMotionNone];
    LWAirPlayReceiver *receiver = [self receiverForItem:item prefix:LWReceiverPrefix];
    if (receiver) [self.destination toggleReceiver:receiver];
    else if ([item isEqualToString:LWPhoneItem]) [self.destination returnToPhone];
    else if ([item isEqualToString:LWRetryItem]) [self retrySearch];
    else if ([item isEqualToString:LWSettingsItem]) {
        [UIApplication.sharedApplication openURL:[NSURL URLWithString:UIApplicationOpenSettingsURLString] options:@{} completionHandler:nil];
    }
}

// MARK: - Messages

/**
 Names what happened after the rows already show where the sound comes from now.
 @param failure Reason reported by the destination.
 @param name Affected speaker or speakers.
 */
- (void)showFailure:(LWAirPlayFailure)failure name:(NSString *)name {
    NSString *format = nil;
    switch (failure) {
        case LWAirPlayFailureRejected: format = LWAirPlayText(@"%@ refused the connection. It may need a password or accept only certain devices.", @"A speaker answered and refused"); break;
        case LWAirPlayFailureRejectedByMac: format = LWAirPlayText(@"%@ doesn’t let Playable connect. On that Mac, open System Settings > General > AirDrop & Continuity. Under “AirPlay Receiver”, allow AirPlay for “Anyone on the Same Network” and turn off the password.", @"A Mac refused. Menu names match macOS"); break;
        case LWAirPlayFailureRejectedByHome: format = LWAirPlayText(@"%@ only accepts certain people or asks for a code. You can change this in the Home app.", @"A HomePod or Apple TV refused"); break;
        case LWAirPlayFailureConnection: format = LWAirPlayText(@"Could not connect to %@.", @"A speaker could not be reached"); break;
        case LWAirPlayFailureRemoval:    format = LWAirPlayText(@"%@ could not be disconnected.", @"A speaker stays in the group"); break;
        case LWAirPlayFailureLost:       format = LWAirPlayText(@"The connection to %@ was lost.", @"A connected speaker went away"); break;
    }
    NSString *message = [NSString localizedStringWithFormat:format, name];
    /// A second loss replaces the text of a message that is still open.
    if ([self.presentedViewController isKindOfClass:UIAlertController.class] && !self.presentedViewController.isBeingDismissed) {
        LWCrossfade(self.presentedViewController.view);
        ((UIAlertController *)self.presentedViewController).message = message;
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:self.title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:LWAirPlayText(@"OK", @"Closes a message about a speaker") style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:LWMotionForView(self.view) != LWViewMotionNone completion:nil];
}
@end
