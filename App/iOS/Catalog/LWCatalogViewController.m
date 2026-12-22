#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "LWPodcastCell.h"
#import "LWPodcastCover.h"
#import "LWArtworkView.h"
#import "LWPodcastDetailsViewController.h"
#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"

/// Outgoing content clears before moving covers settle into their new rows.
static const NSTimeInterval LWFadeDuration = 0.18;

LWViewMotion LWMotionForView(UIView *view) {
    if (!view.window || view.hidden || !UIView.areAnimationsEnabled) return LWViewMotionNone;
    return UIAccessibilityIsReduceMotionEnabled() ? LWViewMotionFade : LWViewMotionMove;
}

/**
 Applies a dissolve after the caller has resolved the motion policy.
 @param view Stable surface containing both presentations.
 */
static void LWApplyFade(UIView *view) {
    /// A later update replaces this transition on the same layer without a completion callback.
    CATransition *fade = CATransition.animation;
    fade.type = kCATransitionFade;
    fade.duration = LWFadeDuration;
    [view.layer addAnimation:fade forKey:kCATransition];
}

void LWCrossfade(UIView *view) {
    if (LWMotionForView(view) != LWViewMotionNone) LWApplyFade(view);
}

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
/// Equal margins and gutters leave three 115 point covers in the 393 point reference.
static const CGFloat LWGridInset = 12;
/// Each gutter clears the neighboring cover's outer favorite mark.
static const CGFloat LWGridGap = LWGridInset;
/// Top breathing room above the first row accommodates the badge overhang.
static const CGFloat LWGridTop = 26;
/// Keep the next row's badge away from the previous caption.
static const CGFloat LWRowGap = 12;
/// The grid keeps three columns in both orientations.
static const NSInteger LWColumns = 3;
/// A missing preference or `NO` selects the grid. `YES` selects one row per podcast.
static NSString *const LWListPreference = @"LWCatalogShowsList";

/// A single UIKit section preserves the shared ordering without introducing headings or empty slots.
@interface LWCatalogViewController () <UICollectionViewDataSource, UICollectionViewDataSourcePrefetching, UICollectionViewDelegateFlowLayout>
/// Only this manager's published results may replace the displayed rows.
@property (nonatomic, strong) LWChannelManager *catalog;
/// The scene supplies its session owner. Offline previews supply a detached one.
@property (nonatomic, strong) LWUserManager *users;
/// The scene handles retries through its existing session path.
@property (nonatomic, copy) dispatch_block_t refresh;
/// Only explicit layout changes write to this store. Previews leave it unset.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// Both presentations share the same collection, ordered rows and filter.
@property (nonatomic) BOOL showsList;
/// Only fresh catalog publications allow failed artwork to try the same sources again.
@property (nonatomic) NSUInteger artworkRevision;
/// Local scope selection, independent of any future tab's scroll position.
@property (nonatomic, strong) UISegmentedControl *filter;
/// A persistent retry action between the filter and existing content, hidden until a refresh fails.
@property (nonatomic, strong) UIButton *warning;
/// The same collection remains mounted while a refresh is pending or fails.
@property (nonatomic, strong) UICollectionView *grid;
/// Index paths identify speculative subscriptions only until the next publication or layout change.
@property (nonatomic, strong) NSMutableDictionary<NSIndexPath *, id<LWArtworkPrefetch>> *prefetches;
/// Zero before the first layout. A new pixel target requires rebinding cells that remain visible.
@property (nonatomic) NSUInteger lastArtworkPixels;
/// Only the last switch can leave a fading copy behind the transparent collection.
@property (nonatomic, weak) UIView *outgoingLayout;
/// Preserve a list anchor in the second or third grid column across consecutive taps.
@property (nonatomic, strong) NSIndexPath *layoutAnchor;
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
    return [self initWithCatalog:catalog userManager:userManager defaults:NSUserDefaults.standardUserDefaults refresh:refresh];
}

- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)userManager defaults:(NSUserDefaults *)defaults refresh:(dispatch_block_t)refresh {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _defaults = defaults;
    _showsList = [defaults boolForKey:LWListPreference];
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
    [center addObserver:self selector:@selector(motionChanged:) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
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
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithImage:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleLayout)];
    [self updateLayoutButtonWithMotion:LWViewMotionNone];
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
    self.prefetches = NSMutableDictionary.new;
    self.grid.prefetchDataSource = self;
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
    [self renderFromTop:NO];
}

/**
 Keeps the native button and VoiceOver label aligned with the next tap.
 @param motion Only full motion allows a symbol replacement effect.
 */
- (void)updateLayoutButtonWithMotion:(LWViewMotion)motion {
    /// Keep the same target throughout the transition.
    UIBarButtonItem *button = self.navigationItem.rightBarButtonItem;
    UIImage *symbol = [UIImage systemImageNamed:self.showsList ? @"square.grid.3x3" : @"list.bullet"];
    button.symbolAnimationEnabled = motion == LWViewMotionMove;
    if (motion == LWViewMotionMove) {
        [button setSymbolImage:symbol withContentTransition:NSSymbolReplaceContentTransition.transition];
    } else {
        if (motion == LWViewMotionFade && self.navigationController) LWCrossfade(self.navigationController.navigationBar);
        button.image = symbol;
    }
    button.accessibilityLabel = self.showsList ? NSLocalizedString(@"Show Grid", @"Switch the podcast list to a grid")
                                               : NSLocalizedString(@"Show List", @"Switch the podcast grid to a list");
}

/**
 Stops movement immediately if the listener enables Reduce Motion during a switch.
 @param note System notification about the current accessibility setting.
 */
- (void)motionChanged:(NSNotification *)note {
    if (UIAccessibilityIsReduceMotionEnabled()) [self finishLayoutTransition];
}

/// Discard only the old presentation. Model positions and image requests are already current.
- (void)finishLayoutTransition {
    [self.outgoingLayout removeFromSuperview];
    self.outgoingLayout = nil;
    for (LWPodcastCell *cell in self.grid.visibleCells) [cell finishLayoutTransition];
}

/// Read the preference on every tap, including after a change in Control Center.
- (void)toggleLayout {
    [self switchLayoutWithMotion:LWMotionForView(self.grid)];
}

/**
 Commits the new layout before animating so neither another tap nor a publication has to wait.
 @param motion Current UIKit policy. Only full motion needs the previous cover positions.
 */
- (void)switchLayoutWithMotion:(LWViewMotion)motion {
    [self.view layoutIfNeeded];
    /// A snapshot holds outgoing text and covers that leave the viewport. It never owns image requests.
    UIView *outgoing = nil;
    /// Use viewport coordinates because restoring the anchor can change the content offset.
    NSMutableDictionary<NSString *, NSValue *> *origins = nil;
    if (motion == LWViewMotionMove) {
        if (self.grid.window) outgoing = [self.grid snapshotViewAfterScreenUpdates:NO];
        origins = NSMutableDictionary.new;
        for (LWPodcastCell *cell in self.grid.visibleCells) {
            /// A second tap starts at the displayed position, even halfway through the first move.
            CALayer *cover = self.grid.window ? cell.cover.layer.presentationLayer : nil;
            CGRect frame = [cell.cover.superview convertRect:cover ? cover.frame : cell.cover.frame toView:self.view];
            origins[cell.accessibilityIdentifier] = [NSValue valueWithCGRect:frame];
        }
    }
    [self finishLayoutTransition];
    if (motion == LWViewMotionFade) LWApplyFade(self.view);
    [UIView performWithoutAnimation:^{ [self applyLayoutSwitch]; }];
    /// Newly visible cells have joined their transfers before the old viewport lets go.
    [self cancelAllPrefetches];
    [self updateLayoutButtonWithMotion:motion];
    if (origins) [self animateCoversFrom:origins outgoing:outgoing];
}

/**
 Animates only the visible destination cells. The old picture supplies departing content.
 @param origins Previous visible cover frames in controller coordinates, keyed by podcast ID.
 @param outgoing Optional snapshot of the old viewport, absent when UIKit cannot capture it.
 */
- (void)animateCoversFrom:(NSDictionary<NSString *, NSValue *> *)origins outgoing:(UIView *)outgoing {
    /// A reversal can catch two covers in the same part of the snapshot.
    CGMutablePathRef cutouts = outgoing ? CGPathCreateMutable() : NULL;
    for (LWPodcastCell *cell in self.grid.visibleCells) {
        NSValue *origin = origins[cell.accessibilityIdentifier];
        if (origin && cutouts) {
            /// Include overhanging marks in the gap above and to the right of the artwork.
            CGRect cutout = CGRectOffset(origin.CGRectValue, -CGRectGetMinX(self.grid.frame), -CGRectGetMinY(self.grid.frame));
            cutout = UIEdgeInsetsInsetRect(cutout, UIEdgeInsetsMake(-LWRowGap, 0, 0, -LWGridGap));
            CGPathAddRect(cutouts, NULL, cutout);
        }
        [cell animateFromCoverFrame:origin ? [cell.cover.superview convertRect:origin.CGRectValue fromView:self.view] : CGRectZero];
    }
    if (!outgoing) return;
    /// Nonzero winding counts overlapping rectangles as one region to remove.
    CGPathRef viewport = CGPathCreateWithRect((CGRect){CGPointZero, self.grid.bounds.size}, NULL);
    CGPathRef remaining = CGPathCreateCopyBySubtractingPath(viewport, cutouts, false);
    CGPathRelease(cutouts);
    CGPathRelease(viewport);
    /// The noninteractive snapshot sits behind the real cells, clipped to their viewport.
    CAShapeLayer *mask = CAShapeLayer.layer;
    mask.frame = outgoing.bounds;
    mask.path = remaining;
    CGPathRelease(remaining);
    outgoing.layer.mask = mask;
    outgoing.frame = self.grid.frame;
    outgoing.userInteractionEnabled = NO;
    outgoing.accessibilityElementsHidden = YES;
    self.outgoingLayout = outgoing;
    [self.view insertSubview:outgoing belowSubview:self.grid];
    [UIView animateWithDuration:LWFadeDuration animations:^{ outgoing.alpha = 0; } completion:^(BOOL finished) {
        [outgoing removeFromSuperview];
    }];
}

/**
 A list item can share its grid row with two earlier podcasts, even across a reorder.
 @returns Visible paths in reading order with the current layout anchor first when still visible.
 */
- (NSArray<NSIndexPath *> *)anchorCandidates {
    /// A removed anchor falls through to the next surviving visible item.
    NSMutableArray<NSIndexPath *> *visible = self.grid.indexPathsForVisibleItems.mutableCopy;
    [visible sortUsingSelector:@selector(compare:)];
    if (self.layoutAnchor && [visible containsObject:self.layoutAnchor]) {
        [visible removeObject:self.layoutAnchor];
        [visible insertObject:self.layoutAnchor atIndex:0];
    }
    return visible;
}

/// Change only layout metrics. Preserve the current scope, playback actions and detail identity.
- (void)applyLayoutSwitch {
    /// Consecutive taps keep the same podcast until the user scrolls or filters.
    NSIndexPath *anchor = self.anchorCandidates.firstObject;
    self.layoutAnchor = anchor;
    CGFloat offset = self.grid.contentOffset.y;
    CGFloat displacement = anchor ? [self.grid layoutAttributesForItemAtIndexPath:anchor].frame.origin.y - offset : 0;
    self.showsList = !self.showsList;
    [self.defaults setBool:self.showsList forKey:LWListPreference];
    [self.grid.collectionViewLayout invalidateLayout];
    [self.grid layoutIfNeeded];
    if (anchor && (offset > 0 || anchor.item > 0)) [self restoreAnchor:anchor displacement:displacement];
    [self.grid layoutIfNeeded];
    [self bindVisibleCellsForIdentifier:nil];
    [self.grid layoutIfNeeded];
}

/**
 A drag chooses a new reading position and dismisses any fading text behind the cells.
 @param scrollView The catalog viewport receiving the gesture.
 */
- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    self.layoutAnchor = nil;
    [self finishLayoutTransition];
}

/// Recompute cell height when Dynamic Type changes while this view is mounted.
- (void)textSizeChanged {
    [self finishLayoutTransition];
    LWCrossfade(self.grid);
    [self.grid.collectionViewLayout invalidateLayout];
    [self.grid.visibleCells makeObjectsPerformSelector:@selector(setNeedsLayout)];
}

/// A deliberate filter change begins at the start of the chosen list.
- (void)scopeChanged {
    [self renderFromTop:YES];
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
    LWCrossfade(self.warning);
    self.warning.enabled = NO;
    if (!self.catalog.liveChannels) [self renderFromTop:NO];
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
    if (fresh) self.artworkRevision++;
    if (!self.isViewLoaded) return;
    [self.grid.refreshControl endRefreshing];
    if (!self.warning.enabled) LWCrossfade(self.warning);
    self.warning.enabled = YES;
    if (!fresh && self.catalog.liveChannels) {
        if (self.warning.hidden) {
            [self finishLayoutTransition];
            LWCrossfade(self.view);
        }
        self.warning.hidden = NO;
        return;
    }
    [self renderFromTop:NO];
}

/**
 Follower changes can reorder the published sections. Listener updates affect only the represented channel.
 @param note Count or subscription change delivered after the model changes.
 */
- (void)updated:(NSNotification *)note {
    if (!self.isViewLoaded || !self.catalog.liveChannels) return;
    if ([note.name isEqual:LWChannelFollowerCountUpdatedNotification]) {
        [self renderFromTop:NO];
        return;
    }
    /// An absent identifier means the current user's subscriptions changed together.
    NSString *identifier = note.userInfo[kUserInfoChannelIdKey];
    [self bindVisibleCellsForIdentifier:identifier];
    if (!identifier || [identifier isEqual:self.details.channelID]) [self updateDetails];
}

/**
 Refreshes on-screen metadata without replacing cells or changing their positions.
 @param identifier Updated podcast, or `nil` to update the entire viewport.
 */
- (void)bindVisibleCellsForIdentifier:(NSString *)identifier {
    for (LWPodcastCell *cell in self.grid.visibleCells) {
        if (identifier && ![identifier isEqual:cell.accessibilityIdentifier]) continue;
        /// The cell can have moved since its last dequeue.
        NSIndexPath *path = [self.grid indexPathForCell:cell];
        if (path && path.item < self.rows.count) [self configureCell:cell atIndexPath:path];
    }
}

/**
 Reads both published sections together and dissolves changes that affect the viewport.
 @param reset A deliberate filter change starts at the top. Publications preserve the reading position.
 */
- (void)renderFromTop:(BOOL)reset {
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
    /// Structural changes dissolve together. Frequent count updates stay local to the changed cells.
    NSArray<LWChannel *> *rows = self.filter.selectedSegmentIndex == LWCatalogScopeAll ? all : live;
    BOOL hideWarning = !(loaded && self.failed);
    BOOL sameOrder = [self.rows isEqualToArray:rows];
    /// A publication can change artwork URLs even when the podcast order stays the same.
    [self cancelAllPrefetches];
    if (reset || self.warning.hidden != hideWarning || !sameOrder || self.message) {
        [self finishLayoutTransition];
        LWCrossfade(self.view);
    } else if (![[self.filter titleForSegmentAtIndex:LWCatalogScopeAll] isEqualToString:total]) {
        LWCrossfade(self.filter);
    }
    [self.filter setTitle:total forSegmentAtIndex:LWCatalogScopeAll];
    self.warning.hidden = hideWarning;
    if (reset) {
        self.layoutAnchor = nil;
        self.grid.contentOffset = CGPointZero;
    }
    if (sameOrder) {
        self.rows = rows;
        [self bindVisibleCellsForIdentifier:nil];
    } else {
        [self replaceRows:rows];
    }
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
    /// A short grid can fit entirely at the top while keeping a list anchor.
    CGFloat offset = self.grid.contentOffset.y;
    /// A removed first item falls through to the next surviving visible podcast.
    NSUInteger destination = NSNotFound;
    /// Preserve fractional scrolling through the top row.
    CGFloat displacement = 0;
    if (offset > 0 || self.layoutAnchor) {
        for (NSIndexPath *path in self.anchorCandidates) {
            destination = [rows indexOfObject:self.rows[path.item]];
            if (destination == NSNotFound) continue;
            displacement = [self.grid layoutAttributesForItemAtIndexPath:path].frame.origin.y - offset;
            break;
        }
    }
    self.layoutAnchor = destination == NSNotFound ? nil : [NSIndexPath indexPathForItem:destination inSection:0];
    self.rows = rows;
    [self.grid reloadData];
    if (!self.layoutAnchor) return;
    [self.view layoutIfNeeded];
    [self restoreAnchor:self.layoutAnchor displacement:displacement];
}

/**
 Keeps the anchor visible even if the new row is shorter than the clipped part of the old one.
 @param path Surviving item in the new layout.
 @param displacement Previous row top relative to the visible viewport.
 */
- (void)restoreAnchor:(NSIndexPath *)path displacement:(CGFloat)displacement {
    CGRect frame = [self.grid layoutAttributesForItemAtIndexPath:path].frame;
    if (-displacement >= CGRectGetHeight(frame)) displacement = 0;
    CGFloat target = CGRectGetMinY(frame) - displacement;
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
        [self configureDetails:self.details channel:channel];
    } else if (self.navigationController.topViewController == self.details) {
        [self.navigationController popViewControllerAnimated:YES];
    }
}

/**
 Binds details before the push and on subsequent catalog updates.
 @param details Destination sharing the catalog's display scale and retry generation.
 @param channel Current podcast for the selected identity.
 */
- (void)configureDetails:(LWPodcastDetailsViewController *)details channel:(LWChannel *)channel {
    details.artworkScale = self.grid.traitCollection.displayScale;
    details.artworkRevision = self.artworkRevision;
    [details showChannel:channel favorite:[self.users.currentUser isSubscribedToChannel:channel] listen:self.listenAction follow:self.favoriteAction];
}

/// The collection already excludes the landscape safe area. Returns the row width inside both margins.
- (CGFloat)rowWidth {
    return MAX(1, CGRectGetWidth(self.grid.bounds) - 2 * LWGridInset);
}

/// Returns the column width rounded down to a physical pixel so all three columns fit.
- (CGFloat)gridEdge {
    /// Detached collections may have no display scale yet.
    CGFloat scale = MAX(1, self.grid.traitCollection.displayScale);
    return MAX(1, floor((self.rowWidth - (LWColumns - 1) * LWGridGap) * scale / LWColumns) / scale);
}

/// Returns the same physical edge for a prepared tile, a visible row and a speculative request.
- (NSUInteger)artworkPixels {
    return [LWPodcastCell artworkPixelsForGridEdge:self.gridEdge scale:self.grid.traitCollection.displayScale];
}

/// A rotation can resize a visible cover without dequeuing its cell again.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    NSUInteger pixels = self.artworkPixels;
    if (pixels == self.lastArtworkPixels) return;
    self.lastArtworkPixels = pixels;
    [self cancelAllPrefetches];
    [self bindVisibleCellsForIdentifier:nil];
}

/// A hidden viewport has no nearby rows. Visible bindings and the decoded cache remain intact.
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    [self cancelAllPrefetches];
}

/// Release speculative consumers before index paths acquire new meanings.
- (void)cancelAllPrefetches {
    for (id<LWArtworkPrefetch> token in self.prefetches.allValues) [token cancel];
    [self.prefetches removeAllObjects];
}

/**
 Preserves UIKit's distance order and ignores duplicate or obsolete paths.
 @param collectionView Catalog viewport requesting nearby artwork.
 @param indexPaths Candidates in order of increasing distance.
 */
- (void)collectionView:(UICollectionView *)collectionView prefetchItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths {
    /// All candidates in this batch share the same viewport.
    NSUInteger pixels = self.artworkPixels;
    for (NSIndexPath *path in indexPaths) {
        if (path.section != 0 || (NSUInteger)path.item >= self.rows.count || self.prefetches[path]) continue;
        self.prefetches[path] = [LWArtworkView prefetchChannel:self.rows[path.item] pixels:pixels revision:self.artworkRevision];
    }
}

/**
 Detaches only unused subscriptions, including a subset of a previous batch.
 @param collectionView Catalog viewport withdrawing candidates.
 @param indexPaths Former candidates, possibly already consumed or invalidated.
 */
- (void)collectionView:(UICollectionView *)collectionView cancelPrefetchingForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths {
    for (NSIndexPath *path in indexPaths) [self cancelPrefetchAtIndexPath:path];
}

/**
 Releases a single speculative consumer without affecting another cell for the same URL.
 @param path Former candidate, ignored after the first cancellation.
 */
- (void)cancelPrefetchAtIndexPath:(NSIndexPath *)path {
    [self.prefetches[path] cancel];
    [self.prefetches removeObjectForKey:path];
}

/**
 Joins pending work before releasing the corresponding speculative subscription.
 @param cell Visible or newly dequeued item.
 @param path Current position in the published catalog.
 */
- (void)configureCell:(LWPodcastCell *)cell atIndexPath:(NSIndexPath *)path {
    /// The same path may represent a different podcast after a publication.
    LWChannel *channel = self.rows[path.item];
    cell.cover.artwork.pixelLimit = self.artworkPixels;
    [cell showChannel:channel favorite:[self.users.currentUser isSubscribedToChannel:channel]
                 list:self.showsList revision:self.artworkRevision];
    [self cancelPrefetchAtIndexPath:path];
}

/// The single section contains exactly the current filter's rows.
- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.rows.count;
}

/// Width comes from the safe viewport after rotation. Height includes both scalable captions.
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (self.showsList) return CGSizeMake(self.rowWidth, [LWPodcastCell listHeightForTraits:collectionView.traitCollection]);
    CGFloat edge = self.gridEdge;
    return CGSizeMake(edge, edge + [LWPodcastCell captionHeightForTraits:collectionView.traitCollection]);
}

/// Reconfiguration and reuse share the same binding path.
- (UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    /// UIKit owns recycling and the active cell registration.
    LWPodcastCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:NSStringFromClass(LWPodcastCell.class) forIndexPath:indexPath];
    [UIView performWithoutAnimation:^{ [self configureCell:cell atIndexPath:indexPath]; }];
    return cell;
}

/// UIKit may prepare a cell before a live count, subscription or layout changes.
- (void)collectionView:(UICollectionView *)collectionView willDisplayCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.item >= self.rows.count) return;
    [UIView performWithoutAnimation:^{ [self configureCell:(LWPodcastCell *)cell atIndexPath:indexPath]; }];
}

/**
 A prepared cell can return to the screen before reuse, so stop any remaining travel here.
 @param collectionView The shared list and grid viewport.
 @param cell Item leaving the screen.
 @param indexPath Former position, which may no longer exist.
 */
- (void)collectionView:(UICollectionView *)collectionView didEndDisplayingCell:(UICollectionViewCell *)cell forItemAtIndexPath:(NSIndexPath *)indexPath {
    [(LWPodcastCell *)cell finishLayoutTransition];
}

/// Keep selection transient. Returning from details restores the same collection and filter.
- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    [collectionView deselectItemAtIndexPath:indexPath animated:NO];
    /// Keep the selected object independent of later index changes.
    LWChannel *channel = self.rows[indexPath.item];
    /// The navigation stack owns the page while visible.
    LWPodcastDetailsViewController *details = LWPodcastDetailsViewController.new;
    self.details = details;
    [self configureDetails:details channel:channel];
    [self.navigationController pushViewController:details animated:YES];
}

@end
