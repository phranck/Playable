#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "LWPodcastCell.h"
#import "LWPodcastDetailsViewController.h"
#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"

/// Positions in the filter follow mockup 01b. All podcasts is the launch selection.
typedef NS_ENUM(NSInteger, LWCatalogScope) {
    /// Only the shared manager's playable section.
    LWCatalogScopeOnAir,
    /// The playable section followed by all remaining podcasts.
    LWCatalogScopeAll
};

/// Horizontal filter margin in the 393 point reference.
static const CGFloat LWFilterInset = 13;
/// The reference segmented control is 123 pixels tall at threefold scale.
static const CGFloat LWFilterHeight = 41;
/// At threefold scale, mockup 01b leaves 34 pixels on either side of two 529 pixel covers.
static const CGFloat LWGridInset = 34.0 / 3;
/// The right cover begins at pixel 616, leaving 53 pixels for the gutter and badge overhang.
static const CGFloat LWGridGap = 53.0 / 3;
/// Top breathing room above the first row accommodates the badge overhang.
static const CGFloat LWGridTop = 26;
/// The caption plus this gap gives the reference row pitch of 232 points.
static const CGFloat LWRowGap = 12;
/// The grid keeps two columns in both orientations.
static const NSInteger LWColumns = 2;

/// A single UIKit section preserves the shared ordering without introducing headings or empty slots.
@interface LWCatalogViewController () <UICollectionViewDataSource, UICollectionViewDelegateFlowLayout>
/// Only this manager's published results may replace the displayed rows.
@property (nonatomic, strong) LWChannelManager *catalog;
/// The scene supplies its session owner. Offline previews supply a detached one.
@property (nonatomic, strong) LWUserManager *users;
/// The scene handles retries through its existing session path.
@property (nonatomic, copy) dispatch_block_t refresh;
/// Local scope selection, independent of any future tab's scroll position.
@property (nonatomic, strong) UISegmentedControl *filter;
/// A persistent retry action between the filter and existing content, hidden until a refresh fails.
@property (nonatomic, strong) UIButton *warning;
/// The same collection remains mounted while a refresh is pending or fails.
@property (nonatomic, strong) UICollectionView *grid;
/// Optional replacement for an empty grid.
@property (nonatomic, strong) LWCatalogMessageView *message;
/// Last rows presented in the selected scope, initially empty.
@property (nonatomic, copy) NSArray<LWChannel *> *rows;
/// A detail page stays bound to its identifier even when the podcast moves out of the selected filter.
@property (nonatomic, weak) LWPodcastDetailsViewController *details;
/// A failed first attempt and a failed refresh use different views. Only a successful fetch resets this flag.
@property (nonatomic) BOOL failed;
/// Prevent concurrent manual retries until the next publication or session failure.
@property (nonatomic) BOOL retrying;
@end

@implementation LWCatalogViewController

- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)userManager refresh:(dispatch_block_t)refresh {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _catalog = catalog;
    _users = userManager;
    _refresh = [refresh copy];
    _failed = catalog.lastError != nil || userManager.sessionRecoveryError != nil;
    _rows = @[];
    self.title = [NSBundle.mainBundle objectForInfoDictionaryKey:(__bridge NSString *)kCFBundleNameKey];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    /// Results also arrive after LiveQuery reconnects or a state changes while details are open.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(loaded:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(recoveryFailed:) name:LWUserSessionRecoveryFailedNotification object:nil];
    for (NSNotificationName name in @[LWChannelFollowerCountUpdatedNotification, LWPushNotificationChannelListenerCountUpdated,
                                      LWChannelSubscriptionUpdatedNotification, LWLogInSuccessNotification, LWLogOutNotification]) {
        [center addObserver:self selector:@selector(updated:) name:name object:nil];
    }
    return self;
}

/// Place fixed filters above the scroll viewport so a refresh warning remains reachable from any row.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.filter = [[UISegmentedControl alloc] initWithItems:@[NSLocalizedString(@"On Air", @"Playable podcasts"), NSLocalizedString(@"All Podcasts", @"Complete catalog")]];
    self.filter.selectedSegmentIndex = LWCatalogScopeAll;
    [self.filter addTarget:self action:@selector(scopeChanged) forControlEvents:UIControlEventValueChanged];
    /// Use a single accessible button to associate retry with its reason.
    UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
    config.title = NSLocalizedString(@"Try Again", @"Retry catalog load");
    config.subtitle = NSLocalizedString(@"Couldn’t refresh podcasts.", @"Previous catalog remains available");
    config.subtitleLineBreakMode = NSLineBreakByWordWrapping;
    config.titleAlignment = UIButtonConfigurationTitleAlignmentCenter;
    self.warning = [UIButton buttonWithConfiguration:config primaryAction:nil];
    [self.warning addTarget:self action:@selector(requestRefresh) forControlEvents:UIControlEventTouchUpInside];
    /// The stack collapses the warning cleanly without modifying any row or its content offset.
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[self.filter, self.warning]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.axis = UILayoutConstraintAxisVertical;
    [self.view addSubview:header];
    /// Both groups feed this continuous flow layout.
    UICollectionViewFlowLayout *layout = UICollectionViewFlowLayout.new;
    layout.sectionInset = UIEdgeInsetsMake(LWGridTop, LWGridInset, LWGridGap, LWGridInset);
    layout.minimumInteritemSpacing = LWGridGap;
    layout.minimumLineSpacing = LWRowGap;
    self.grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.grid.translatesAutoresizingMaskIntoConstraints = NO;
    self.grid.backgroundColor = UIColor.clearColor;
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.grid.alwaysBounceVertical = YES;
    self.grid.delegate = self;
    self.grid.dataSource = self;
    self.grid.refreshControl = UIRefreshControl.new;
    [self.grid.refreshControl addTarget:self action:@selector(requestRefresh) forControlEvents:UIControlEventValueChanged];
    [self.grid registerClass:LWPodcastCell.class forCellWithReuseIdentifier:NSStringFromClass(LWPodcastCell.class)];
    [self.view addSubview:self.grid];
    /// The system navigation bar and any future tab or playback bars determine available space.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:LWFilterInset],
        [header.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-LWFilterInset],
        [self.filter.heightAnchor constraintEqualToConstant:LWFilterHeight],
        [self.grid.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [self.grid.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [self.grid.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.grid.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
    ]];
    [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class] withAction:@selector(textSizeChanged)];
    [self render];
}

/// Recompute cell height when Dynamic Type changes while this view is mounted.
- (void)textSizeChanged {
    [self.grid.collectionViewLayout invalidateLayout];
    [self.grid.visibleCells makeObjectsPerformSelector:@selector(setNeedsLayout)];
}

/// A deliberate filter change begins at the start of the chosen list.
- (void)scopeChanged {
    self.grid.contentOffset = CGPointZero;
    [self render];
}

/// The empty live segment offers a direct route back to the full list.
- (void)showAll {
    self.filter.selectedSegmentIndex = LWCatalogScopeAll;
    [self scopeChanged];
}

/// The first retry replaces the empty view with progress. A refresh retains its warning until success.
- (void)requestRefresh {
    if (self.retrying) return;
    if (self.users.isRecoveringSession) {
        [self.grid.refreshControl endRefreshing];
        return;
    }
    self.retrying = YES;
    self.warning.enabled = NO;
    if (!self.catalog.liveChannels) [self render];
    if (self.users.sessionRecoveryError) {
        // The scene loads the catalog after the replacement guest is accepted.
        [self.users retrySessionRecovery];
        return;
    }
    self.refresh();
}

/**
 Receives the complete result after the shared manager adopts changed objects and sorts both sections.
 @param note Publication from this controller's catalog only.
 */
- (void)loaded:(NSNotification *)note {
    self.failed = self.catalog.lastError != nil || self.users.sessionRecoveryError != nil;
    [self finishAttemptWithFreshCatalog:self.catalog.lastError == nil];
}

/**
 A guest recovery can fail before the first catalog request is ever issued.
 @param note Main queue notification carrying the recovery error.
 */
- (void)recoveryFailed:(NSNotification *)note {
    [self loadingFailed];
}

- (void)loadingFailed {
    self.failed = YES;
    [self finishAttemptWithFreshCatalog:NO];
}

/**
 A failed request changes the header alone if a catalog is already visible.
 @param fresh Whether new rows arrived, even if an independent session failure is still pending.
 */
- (void)finishAttemptWithFreshCatalog:(BOOL)fresh {
    self.retrying = NO;
    if (!self.isViewLoaded) return;
    [self.grid.refreshControl endRefreshing];
    self.warning.enabled = YES;
    if (!fresh && self.catalog.liveChannels) {
        self.warning.hidden = NO;
        return;
    }
    [self render];
}

/**
 Follower changes can reorder the published sections. Listener updates affect only the represented channel.
 @param note Count or subscription change delivered after the model changes.
 */
- (void)updated:(NSNotification *)note {
    if (!self.isViewLoaded || !self.catalog.liveChannels) return;
    if ([note.name isEqual:LWChannelFollowerCountUpdatedNotification]) {
        [self render];
        return;
    }
    /// An absent identifier means the current user's subscriptions changed together.
    NSString *identifier = note.userInfo[kUserInfoChannelIdKey];
    for (LWPodcastCell *cell in self.grid.visibleCells) {
        if (identifier && ![identifier isEqual:cell.accessibilityIdentifier]) continue;
        /// The cell can have moved since its last dequeue.
        NSIndexPath *path = [self.grid indexPathForCell:cell];
        if (path && path.item < self.rows.count) [self configureCell:cell channel:self.rows[path.item]];
    }
    if (!identifier || [identifier isEqual:self.details.channelID]) [self updateDetails];
}

/// Read the published sections together. A missing result is distinct from a successful empty catalog.
- (void)render {
    /// `liveChannels` is `nil` until the first successful fetch, including when no one is streaming.
    BOOL loaded = self.catalog.liveChannels != nil;
    /// The manager owns ordering and playability on both platforms.
    NSDictionary *sections = loaded ? self.catalog.channelsForCurrentFilterCriteria : nil;
    /// Concatenation keeps the final odd playable item alongside the first offline item.
    NSArray *live = sections[@(LWChannelSectionLive)] ?: @[];
    /// The count always includes both groups regardless of the visible segment.
    NSArray *all = [live arrayByAddingObjectsFromArray:sections[@(LWChannelSectionOffline)] ?: @[]];
    /// No total is advertised before the first result.
    NSString *total = loaded ? [NSString localizedStringWithFormat:NSLocalizedString(@"All Podcasts (%ld)", @"Total enabled podcasts"), (long)all.count] : NSLocalizedString(@"All Podcasts", @"Complete catalog");
    [self.filter setTitle:total forSegmentAtIndex:LWCatalogScopeAll];
    self.warning.hidden = !(loaded && self.failed);
    [self replaceRows:self.filter.selectedSegmentIndex == LWCatalogScopeAll ? all : live];
    [self updateDetails];
    [self.message removeFromSuperview];
    self.message = nil;
    self.grid.hidden = !self.rows.count;
    if (self.rows.count) return;
    /// Keep a successful empty list distinct from a failed first request.
    LWCatalogMessage reason = all.count ? LWCatalogMessageNoLive : LWCatalogMessageEmpty;
    if (!loaded) reason = self.failed && !self.retrying ? LWCatalogMessageUnavailable : LWCatalogMessageLoading;
    self.message = [[LWCatalogMessageView alloc] initWithMessage:reason target:self action:reason == LWCatalogMessageNoLive ? @selector(showAll) : @selector(requestRefresh)];
    self.message.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.message];
    [NSLayoutConstraint activateConstraints:@[
        [self.message.topAnchor constraintEqualToAnchor:self.grid.topAnchor],
        [self.message.bottomAnchor constraintEqualToAnchor:self.grid.bottomAnchor],
        [self.message.leadingAnchor constraintEqualToAnchor:self.grid.leadingAnchor],
        [self.message.trailingAnchor constraintEqualToAnchor:self.grid.trailingAnchor]
    ]];
}

/**
 Retains the first surviving visible podcast and its position within the viewport when the order changes.
 @param rows The complete new ordered list for this segment, possibly empty.
 */
- (void)replaceRows:(NSArray<LWChannel *> *)rows {
    if ([self.rows isEqualToArray:rows]) {
        self.rows = rows;
        [self.grid reconfigureItemsAtIndexPaths:self.grid.indexPathsForVisibleItems];
        return;
    }
    /// An unchanged top edge lets a newly live show appear at the beginning.
    CGFloat offset = self.grid.contentOffset.y;
    /// A removed first item falls through to the next surviving visible podcast.
    NSUInteger destination = NSNotFound;
    /// Preserve fractional scrolling through the top row.
    CGFloat displacement = 0;
    if (offset > 0) {
        for (NSIndexPath *path in [self.grid.indexPathsForVisibleItems sortedArrayUsingSelector:@selector(compare:)]) {
            destination = [rows indexOfObject:self.rows[path.item]];
            if (destination == NSNotFound) continue;
            displacement = [self.grid layoutAttributesForItemAtIndexPath:path].frame.origin.y - offset;
            break;
        }
    }
    self.rows = rows;
    [self.grid reloadData];
    if (destination == NSNotFound) return;
    [self.view layoutIfNeeded];
    /// Clamp a moved anchor near the bottom to the new scrollable extent.
    NSIndexPath *path = [NSIndexPath indexPathForItem:destination inSection:0];
    /// A moved item can belong to either column in the destination row.
    CGFloat target = [self.grid layoutAttributesForItemAtIndexPath:path].frame.origin.y - displacement;
    /// Never manufacture overscroll for short lists.
    CGFloat limit = self.grid.contentSize.height - CGRectGetHeight(self.grid.bounds);
    self.grid.contentOffset = CGPointMake(0, MAX(0, MIN(limit, target)));
}

/// A podcast that goes offline can leave the live segment while remaining available in details.
- (void)updateDetails {
    if (!self.details) return;
    /// Lookup ignores the current filter and follows the original catalog identity.
    LWChannel *channel = [self.catalog loadedChannelWithId:self.details.channelID];
    if (channel) {
        [self.details showChannel:channel favorite:[self.users.currentUser isSubscribedToChannel:channel] listen:self.listenAction follow:self.favoriteAction];
    } else if (self.navigationController.topViewController == self.details) {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

/**
 Binds the listener's subscription independently of the broadcast state.
 @param cell Visible or newly dequeued item.
 @param channel Published podcast at the cell's current position.
 */
- (void)configureCell:(LWPodcastCell *)cell channel:(LWChannel *)channel {
    [cell showChannel:channel favorite:[self.users.currentUser isSubscribedToChannel:channel]];
}

/// The single section contains exactly the current filter's rows.
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.rows.count;
}

/// Width comes from the safe viewport after rotation. Height includes both scalable captions.
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    /// Round down to a physical pixel so UIKit always fits the second item.
    CGFloat scale = MAX(1, collectionView.traitCollection.displayScale);
    /// The safe area already excludes any landscape sensor housing.
    CGFloat available = CGRectGetWidth(collectionView.bounds) * scale - (2 * LWGridInset + LWGridGap) * scale;
    CGFloat edge = MAX(1, floor(available / LWColumns) / scale);
    return CGSizeMake(edge, edge + [LWPodcastCell captionHeightForTraits:collectionView.traitCollection]);
}

/// Reconfiguration and reuse share the same binding path.
- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    /// UIKit owns recycling and the active cell registration.
    LWPodcastCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:NSStringFromClass(LWPodcastCell.class) forIndexPath:indexPath];
    [self configureCell:cell channel:self.rows[indexPath.item]];
    return cell;
}

/// Keep selection transient. Returning from details restores the same grid instance and filter.
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [collectionView deselectItemAtIndexPath:indexPath animated:NO];
    /// Keep the selected object independent of later index changes.
    LWChannel *channel = self.rows[indexPath.item];
    /// The navigation stack owns the page while visible.
    LWPodcastDetailsViewController *details = LWPodcastDetailsViewController.new;
    self.details = details;
    [details showChannel:channel favorite:[self.users.currentUser isSubscribedToChannel:channel] listen:self.listenAction follow:self.favoriteAction];
    [self.navigationController pushViewController:details animated:YES];
}

@end
