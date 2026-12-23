#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "LWCatalogSectionHeading.h"
#import "LWActivitySections.h"
#import "LWSettingsViewController.h"
#import "LWLanguageViewController.h"
#import "LWAboutViewController.h"
#import "LWAccountViewController.h"
#import "LWAudioSettingsViewController.h"
#import "LWSettingsUI.h"
#import "LWAppLanguage.h"
#import "LWPodcastCell.h"
#import "LWPodcastCover.h"
#import "LWArtworkLoader.h"
#import "LWArtworkView.h"
#import "LWPodcastDetailsViewController.h"
#import "LWFullPlayerViewController.h"
#import "LWPlayerPanel.h"
#import "LWLivePlayer.h"
#import "LWLinkRouter.h"
#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"

/// The portrait fills the space of the neighboring toolbar symbols.
static const CGFloat LWToolbarPortraitEdge = 28;

/**
 Crops a photo to a circle and keeps its colors, which a toolbar would otherwise tint.
 @param photo Decoded profile image of any aspect ratio.
 @returns A centered portrait at toolbar size.
 */
static UIImage *LWToolbarPortrait(UIImage *photo) {
    CGRect bounds = CGRectMake(0, 0, LWToolbarPortraitEdge, LWToolbarPortraitEdge);
    CGFloat scale = LWToolbarPortraitEdge / MIN(photo.size.width, photo.size.height);
    CGSize size = CGSizeMake(photo.size.width * scale, photo.size.height * scale);
    CGRect target = CGRectMake((LWToolbarPortraitEdge - size.width) / 2, (LWToolbarPortraitEdge - size.height) / 2, size.width, size.height);
    UIImage *portrait = [[[UIGraphicsImageRenderer alloc] initWithSize:bounds.size] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [[UIBezierPath bezierPathWithOvalInRect:bounds] addClip];
        [photo drawInRect:target];
    }];
    return [portrait imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
}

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

/**
 Lets a control float above scrolling covers on systems whose own bars are made of glass.
 @param control Filter or search field that keeps its size and accessibility.
 @returns A glass capsule around the control, or the control itself before iOS 26.
 */
static UIView *LWFloatingControl(UIView *control) {
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        effect.interactive = YES;
        UIVisualEffectView *glass = [[UIVisualEffectView alloc] initWithEffect:effect];
        glass.cornerConfiguration = UICornerConfiguration.capsuleConfiguration;
        control.translatesAutoresizingMaskIntoConstraints = NO;
        [glass.contentView addSubview:control];
        [NSLayoutConstraint activateConstraints:@[
            [control.topAnchor constraintEqualToAnchor:glass.contentView.topAnchor],
            [control.bottomAnchor constraintEqualToAnchor:glass.contentView.bottomAnchor],
            [control.leadingAnchor constraintEqualToAnchor:glass.contentView.leadingAnchor],
            [control.trailingAnchor constraintEqualToAnchor:glass.contentView.trailingAnchor]
        ]];
        return glass;
    }
    return control;
}

/// Positions in the filter follow mockup 01b. All podcasts is the launch selection.
typedef NS_ENUM(NSInteger, LWCatalogScope) {
    /// Only the shared manager's playable section.
    LWCatalogScopeOnAir,
    /// The playable section followed by all remaining podcasts.
    LWCatalogScopeAll
};

/// Each tab keeps its own viewport and navigation history over the same ordered catalog.
typedef NS_ENUM(NSInteger, LWCatalogTab) {
    /// The launch tab retains the live or all segment.
    LWCatalogTabPodcasts,
    /// Membership comes from the current listener, including pending choices.
    LWCatalogTabFavorites,
    /// The search field always starts with the entire catalog.
    LWCatalogTabSearch
};

/// The field in mockup 04 occupies 132 pixels at threefold scale.
static const CGFloat LWSearchHeight = 44;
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

/// The capsule clears the tab bar by 24 pixels at threefold scale in mockups 03, 04 and 06.
static const CGFloat LWAccessoryGap = 8;
/// Covers the furthest reach of a badge beyond its cover at the largest badge size.
static const CGFloat LWBadgeOverhang = 12;

/// One accessory stays above the navigation stacks, including pushed detail pages.
@interface LWCatalogTabs : UITabBarController <LWLinkPresenting>
/// The session survives tab changes and modal transitions. Absent for offline previews.
@property (nonatomic, strong) LWLivePlayer *player;
/// The same pending choices and retry queue as every catalog page.
@property (nonatomic, strong) LWPodcastFavorites *favorites;
/// This single capsule also supplies the current artwork to the full presentation.
@property (nonatomic, strong) LWPlayerPanel *mini;
/// A later message replaces the text of one still on screen.
@property (nonatomic, weak) UIAlertController *notice;
/// Held only while a sheet above the details is leaving.
@property (nonatomic, copy) NSString *waitingNotice;
/// UIKit rejects a new presentation until the dismissal has finished.
@property (nonatomic) BOOL uncovering;
/**
 Attaches both layouts to an existing session without starting playback.
 @param player Scene owner of connections and playback changes.
 @param favorites Selection already installed on all three pages.
 */
- (void)attachPlayer:(LWLivePlayer *)player favorites:(LWPodcastFavorites *)favorites;
@end

/// Uses the private state of the pages, so the implementation follows their declaration.
@interface LWCatalogTabs (Language)
/// Replaces every page and the capsule after the language changed. Playback and the open sheet continue.
- (void)reloadLanguage;
@end

/// The tabs reach their root pages without knowing the filter, query or layout.
@interface LWCatalogViewController (Links)
/**
 Opens details above this page. Filter, query and scroll position stay as they are.
 @param channel Podcast from the complete catalog, whether or not this page lists it.
 @param animated UIKit's navigation policy.
 */
- (void)showDetailsForChannel:(LWChannel *)channel animated:(BOOL)animated;
@end

@implementation LWCatalogTabs

- (void)showPodcast:(LWChannel *)channel {
    BOOL animated = LWMotionForView(self.view) != LWViewMotionNone;
    UINavigationController *stack = (UINavigationController *)self.selectedViewController;
    [(LWCatalogViewController *)stack.viewControllers.firstObject showDetailsForChannel:channel animated:animated];
    if (!self.presentedViewController || self.presentedViewController.isBeingDismissed || self.uncovering) return;
    self.uncovering = YES;
    [self dismissViewControllerAnimated:animated completion:^{
        self.uncovering = NO;
        /// Taking the text first keeps a repeated completion from presenting it again.
        NSString *text = self.waitingNotice;
        self.waitingNotice = nil;
        if (text) [self showNotice:text];
    }];
}

- (void)showNotice:(NSString *)text {
    if (self.uncovering) {
        self.waitingNotice = text;
        return;
    }
    if (self.notice && !self.notice.isBeingDismissed) {
        LWCrossfade(self.notice.view);
        self.notice.message = text;
        return;
    }
    /// A target without details leaves an open sheet in place and speaks above it.
    UIViewController *top = self;
    while (top.presentedViewController && !top.presentedViewController.isBeingDismissed) top = top.presentedViewController;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:nil message:text preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:NSLocalizedStringFromTable(@"OK", @"Links", @"Closes a message about a link")
                                              style:UIAlertActionStyleDefault handler:nil]];
    self.notice = alert;
    [top presentViewController:alert animated:LWMotionForView(top.view) != LWViewMotionNone completion:nil];
}

- (void)attachPlayer:(LWLivePlayer *)player favorites:(LWPodcastFavorites *)favorites {
    self.player = player;
    self.favorites = favorites;
    /// A view must not retain its presenting controller through the expansion callback.
    __weak typeof(self) weakSelf = self;
    self.mini = [[LWPlayerPanel alloc] initWithPlayer:player expand:^{ [weakSelf expandPlayer]; }];
    [self.view addSubview:self.mini];
    [NSNotificationCenter.defaultCenter removeObserver:self name:LWPlaybackDidChangeNotification object:player];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playbackChanged:) name:LWPlaybackDidChangeNotification object:player];
    [self.view setNeedsLayout];
}

/// Returns a presentation that shares the current cover, favorites and transport without initiating a request.
- (LWFullPlayerViewController *)fullPlayer {
    if (!self.player.currentChannel || self.presentedViewController) return nil;
    return [[LWFullPlayerViewController alloc] initWithCompactPanel:self.mini favorites:self.favorites];
}

/// The tab controller presents over the entire scene and retains the current navigation state.
- (void)expandPlayer {
    LWFullPlayerViewController *full = self.fullPlayer;
    if (!full) return;
    [self presentViewController:full animated:LWMotionForView(self.view) != LWViewMotionNone completion:^{
        [full presentationDidFinish];
    }];
}

/**
 Reconcile the viewport in the same transaction as the capsule's visibility fade.
 @param note Main queue change from the scene player. Clock ticks do not arrive here.
 */
- (void)playbackChanged:(NSNotification *)note {
    [self.view setNeedsLayout];
}

/// Follow the system bar through rotations and tab switches without changing the bar itself.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    if (!self.mini) return;
    /// The bar may live inside a UIKit container. Convert its bounds before positioning the capsule.
    CGRect bar = [self.tabBar convertRect:self.tabBar.bounds toView:self.view];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGFloat height = self.mini.intrinsicContentSize.height;
    CGFloat bottom = MIN(CGRectGetMaxY(safe), CGRectGetMinY(bar));
    if (@available(iOS 26.0, *)) {
        /// The floating bar can reserve more space than its visible frame.
        CGRect content = self.contentLayoutGuide.layoutFrame;
        if (!CGRectIsEmpty(content)) bottom = MIN(bottom, CGRectGetMaxY(content));
    }
    self.mini.frame = CGRectMake(CGRectGetMinX(safe) + LWGridInset, bottom - LWAccessoryGap - height,
                                 MAX(0, CGRectGetWidth(safe) - 2 * LWGridInset), height);
    if (self.view.subviews.lastObject != self.mini) [self.view bringSubviewToFront:self.mini];
    /// Each stack already excludes the system bar. Reserve only the additional obstruction.
    CGFloat reserve = self.player.currentChannel ? height + LWAccessoryGap : 0;
    for (UIViewController *stack in self.viewControllers) {
        UIEdgeInsets insets = stack.additionalSafeAreaInsets;
        if (insets.bottom == reserve) continue;
        insets.bottom = reserve;
        stack.additionalSafeAreaInsets = insets;
    }
}
@end

/// All podcasts appear in four activity sections. Every other filter is one section without a heading.
@interface LWCatalogViewController () <UICollectionViewDataSource, UICollectionViewDataSourcePrefetching, UICollectionViewDelegateFlowLayout, UISearchTextFieldDelegate, UITabBarControllerDelegate>
/// The default is Podcasts. Each navigation root gets its role before the view loads.
@property (nonatomic) LWCatalogTab catalogTab;
/// Shared selection and retry state, absent on a standalone read-only page.
@property (nonatomic, strong) LWPodcastFavorites *favorites;
/// Application account shared by the toolbar and Settings. `nil` hides both entry points.
@property (nonatomic, strong) LWAccountSession *account;
/// Updates the open Settings row after its account sheet changes the identity. Initially `nil`.
@property (nonatomic, copy) dispatch_block_t accountRefresh;
/// Name last supplied to Settings, or `nil` for a guest. Progress updates leave the row untouched.
@property (nonatomic, copy) NSString *accountName;
/// Shows the listener's photo or a symbol for the session state. Absent without an account.
@property (nonatomic, strong) UIBarButtonItem *accountButton;
/// Identity shown by the button. Progress updates of the same identity leave it untouched.
@property (nonatomic, strong) LWAccountProfile *shownProfile;
/// Pending photo of the shown identity. Canceled when another identity replaces it.
@property (nonatomic, strong) LWArtworkRequest *avatarRequest;
/// Only the Search tab creates a text field. Its query survives navigation and tab switches.
@property (nonatomic, strong) UISearchTextField *searchField;
/// The empty Favorites view supplies its own heading.
@property (nonatomic, strong) UILabel *favoriteHeading;
/// Only this manager's published results may replace the displayed rows.
@property (nonatomic, strong) LWChannelManager *catalog;
/// The scene supplies its session owner. Offline previews supply a detached one.
@property (nonatomic, strong) LWUserManager *users;
/// The scene handles retries through its existing session path.
@property (nonatomic, copy) dispatch_block_t refresh;
/// Layout preference and pending choices for saved users. Previews leave it unset.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// Both presentations share the same collection, ordered rows and filter.
@property (nonatomic) BOOL showsList;
/// Only fresh catalog publications allow failed artwork to try the same sources again.
@property (nonatomic) NSUInteger artworkRevision;
/// Only the Podcasts tab has a live or all segment.
@property (nonatomic, strong) UISegmentedControl *filter;
/// A persistent retry action between the filter and existing content, hidden until a refresh fails.
@property (nonatomic, strong) UIButton *warning;
/// Filter, search field or heading with the warning below. It floats above the grid from iOS 26 on.
@property (nonatomic, strong) UIStackView *header;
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
/// Podcasts of the selected scope by UIKit section, including those a collapsed section hides.
@property (nonatomic, copy) NSArray<NSArray<LWChannel *> *> *groups;
/// The same podcasts in one list, initially empty.
@property (nonatomic, copy, readonly) NSArray<LWChannel *> *rows;
/// Activity sections the listener has collapsed. Only the complete catalog has any.
@property (nonatomic, copy) NSIndexSet *collapsedSections;
/// How the Podcasts tab sorts both of its segments. Favorites and Search keep the published order.
@property (nonatomic) LWActivityOrder sortOrder;
/// Opens the menu with the three orders. Only the Podcasts tab has it.
@property (nonatomic, strong) UIBarButtonItem *sortButton;
/// A detail page stays bound to its identifier even when the podcast moves out of the selected filter.
@property (nonatomic, weak) LWPodcastDetailsViewController *details;
/// A failed first attempt and a failed refresh use different views. Only a successful fetch resets this flag.
@property (nonatomic) BOOL failed;
/// Reading position of the page this one replaced. Cleared by the first layout pass that finds the list there.
@property (nonatomic, strong) NSValue *restoredOffset;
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
    _groups = @[@[]];
    _rows = @[];
    _collapsedSections = [LWActivitySections collapsedSectionsInDefaults:defaults];
    _sortOrder = [LWActivitySections orderInDefaults:defaults];
    self.title = [NSBundle.mainBundle objectForInfoDictionaryKey:(__bridge NSString *)kCFBundleNameKey];
    self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeAlways;
    self.navigationItem.backButtonDisplayMode = UINavigationItemBackButtonDisplayModeMinimal;
    /// Results also arrive after LiveQuery reconnects or a state changes while details are open.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(loaded:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(availabilityChanged:) name:LWPushNotificationChannelStateUpdated object:catalog];
    [center addObserver:self selector:@selector(availabilityChanged:) name:LWCatalogDidRegroupNotification object:catalog];
    [center addObserver:self selector:@selector(motionChanged:) name:UIAccessibilityReduceMotionStatusDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(recoveryFailed:) name:LWUserSessionRecoveryFailedNotification object:nil];
    for (NSNotificationName name in @[LWLogOutNotification, LWLogInSuccessNotification]) {
        [center addObserver:self selector:@selector(listenerChanged:) name:name object:nil];
    }
    for (NSNotificationName name in @[LWChannelFollowerCountUpdatedNotification, LWPushNotificationChannelListenerCountUpdated]) {
        [center addObserver:self selector:@selector(updated:) name:name object:nil];
    }
    return self;
}

- (UITabBarController *)catalogTabsWithPlayer:(LWLivePlayer *)player favorites:(LWPodcastFavorites *)favorites account:(LWAccountSession *)account {
    self.favorites = favorites;
    self.account = account;
    return [self catalogTabsWithPlayer:player];
}

+ (void)reloadLanguageInTabs:(UITabBarController *)tabs {
    [(LWCatalogTabs *)tabs reloadLanguage];
}

- (UITabBarController *)catalogTabsWithPlayer:(LWLivePlayer *)player {
    if (!player) return self.catalogTabs;
    LWChannelManager *catalog = self.catalog;
    self.listenAction = ^UIAction *(LWChannel *channel) {
        /// The action can outlive a publication. Keep the ID and resolve the registration on air at the tap.
        NSString *identifier = channel.channelId.copy;
        if (![player playableIdentifierForPodcast:channel]) return nil;
        return [UIAction actionWithTitle:NSLocalizedStringFromTable(@"Listen Live", @"Playback", @"Start the live podcast from details")
                                  image:[UIImage systemImageNamed:@"play.fill"] identifier:nil handler:^(UIAction *action) {
            NSString *playable = [player playableIdentifierForPodcast:[catalog podcastWithId:identifier]];
            if (playable) [player requestIdentifier:playable];
        }];
    };
    /// The root installs the same favorites object on each page while building these stacks.
    LWCatalogTabs *tabs = (LWCatalogTabs *)self.catalogTabs;
    [LWCatalogViewController observePlayer:player inStacks:tabs.viewControllers];
    [tabs attachPlayer:player favorites:self.favorites];
    return tabs;
}

/**
 Lets every page update its Listen Live action when playback becomes possible or impossible.
 @param player Shared session of this window.
 @param stacks Navigation stacks with a catalog page at their root.
 */
+ (void)observePlayer:(LWLivePlayer *)player inStacks:(NSArray<UINavigationController *> *)stacks {
    for (UINavigationController *stack in stacks) {
        [NSNotificationCenter.defaultCenter addObserver:stack.viewControllers.firstObject selector:@selector(availabilityChanged:)
                                                  name:LWLivePlaybackAvailabilityDidChangeNotification object:player];
    }
}

- (UITabBarController *)catalogTabs {
    /// Keep a single selection even when the same podcast is open in several navigation stacks.
    if (!self.favorites) {
        /// Detached previews and standalone callers have no application session.
        self.favorites = [[LWPodcastFavorites alloc] initWithUsers:self.users defaults:self.defaults];
        if (self.catalog.liveChannels || !self.defaults) [self.favorites reload];
    }
    /// Use a standard Search tab with its own landing page and inline field.
    LWCatalogTabs *tabs = LWCatalogTabs.new;
    tabs.delegate = self;
    tabs.viewControllers = self.catalogStacks;
    tabs.tabBar.tintColor = UIColor.labelColor;
    return tabs;
}

/// Creates the three navigation stacks in the current language, with this page at the root of the first.
- (NSArray<UINavigationController *> *)catalogStacks {
    /// The tab order and symbols follow the iPhone catalog mockups.
    NSArray *titles = @[NSLocalizedString(@"Podcasts", @"Catalog tab"), NSLocalizedString(@"Favorites", @"Followed podcasts tab"),
                        NSLocalizedString(@"Search", @"Search tab")];
    NSArray *symbols = @[@"square.grid.2x2.fill", @"hand.thumbsup.fill", @"magnifyingglass"];
    /// UIKit retains each stack while a different tab is selected.
    NSMutableArray *stacks = NSMutableArray.new;
    for (NSInteger index = LWCatalogTabPodcasts; index <= LWCatalogTabSearch; index++) {
        /// The preview subclass also isolates requests made from either additional tab.
        LWCatalogViewController *page = index == LWCatalogTabPodcasts ? self : self.successor;
        page.catalogTab = index;
        if (self.account) {
            [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(accountChanged:) name:LWAccountSessionDidChange object:self.account];
        }
        [NSNotificationCenter.defaultCenter addObserver:page selector:@selector(favoritesChanged:) name:LWPodcastFavoritesDidChangeNotification object:self.favorites];
        if (index != LWCatalogTabPodcasts) page.title = titles[index];
        /// The tab name stays distinct from the large app title on the first page.
        UINavigationController *stack = [[UINavigationController alloc] initWithRootViewController:page];
        stack.navigationBar.prefersLargeTitles = YES;
        stack.navigationBar.tintColor = UIColor.labelColor;
        stack.tabBarItem = [[UITabBarItem alloc] initWithTitle:titles[index] image:[UIImage systemImageNamed:symbols[index]] tag:index];
        [stacks addObject:stack];
    }
    return stacks;
}

/// Creates a page with the same data sources, not yet assigned to a tab.
- (LWCatalogViewController *)successor {
    LWCatalogViewController *page = [[self.class alloc] initWithCatalog:self.catalog userManager:self.users
                                                               defaults:self.defaults refresh:self.refresh];
    page.favorites = self.favorites;
    page.listenAction = self.listenAction;
    page.account = self.account;
    return page;
}

/**
 Continues where the replaced page of the same tab stopped.
 @param page Page in the previous language. One that was never shown has no state to adopt.
 */
- (void)adoptStateOfPage:(LWCatalogViewController *)page {
    self.failed = page.failed;
    self.retrying = page.retrying;
    self.artworkRevision = page.artworkRevision;
    self.showsList = page.showsList;
    self.collapsedSections = page.collapsedSections;
    self.sortOrder = page.sortOrder;
    if (!page.isViewLoaded) return;
    [self loadViewIfNeeded];
    [self updateSortButton];
    self.filter.selectedSegmentIndex = page.filter.selectedSegmentIndex;
    self.searchField.text = page.searchField.text;
    [self renderFromTop:NO];
    self.restoredOffset = [NSValue valueWithCGPoint:page.grid.contentOffset];
    LWChannel *open = page.details ? [self.catalog podcastWithId:page.details.channelID] : nil;
    if (open) [self showDetailsForChannel:open animated:NO];
}

/**
 Dissolves visible content on a tab switch without animating a repeated selection.
 @param tabBarController Owner of all three independent stacks.
 @param viewController Destination stack.
 @returns `YES` even for an empty Favorites tab.
 */
- (BOOL)tabBarController:(UITabBarController *)tabBarController shouldSelectViewController:(UIViewController *)viewController {
    if (viewController != tabBarController.selectedViewController) LWCrossfade(tabBarController.view);
    return YES;
}

/**
 Keep layout preference changes made on another tab anchored to this tab's own row.
 @param animated UIKit's navigation policy.
 */
- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.defaults && self.showsList != [self.defaults boolForKey:LWListPreference]) [self toggleLayout];
}

/// Returns the single scope control or heading appropriate for this tab.
- (UIView *)scopeHeader {
    if (self.catalogTab == LWCatalogTabSearch) {
        self.searchField = UISearchTextField.new;
        self.searchField.placeholder = NSLocalizedString(@"Search podcasts or creators", @"Catalog search scope");
        self.searchField.clearButtonMode = UITextFieldViewModeAlways;
        self.searchField.returnKeyType = UIReturnKeySearch;
        self.searchField.autocorrectionType = UITextAutocorrectionTypeNo;
        self.searchField.autocapitalizationType = UITextAutocapitalizationTypeNone;
        self.searchField.delegate = self;
        [self.searchField.heightAnchor constraintGreaterThanOrEqualToConstant:LWSearchHeight].active = YES;
        [self.searchField addTarget:self action:@selector(scopeChanged) forControlEvents:UIControlEventEditingChanged];
        if (@available(iOS 26.0, *)) {
            /// The surrounding glass replaces the field's own fill.
            self.searchField.borderStyle = UITextBorderStyleNone;
            self.searchField.backgroundColor = UIColor.clearColor;
        }
        return LWFloatingControl(self.searchField);
    }
    if (self.catalogTab == LWCatalogTabFavorites) {
        self.favoriteHeading = UILabel.new;
        self.favoriteHeading.text = NSLocalizedString(@"Favorite Podcasts", @"Favorites heading");
        /// Match the bold section heading while preserving Dynamic Type scaling.
        UIFontDescriptor *heading = [UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleHeadline];
        self.favoriteHeading.font = [UIFont fontWithDescriptor:[heading fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0];
        self.favoriteHeading.adjustsFontForContentSizeCategory = YES;
        self.favoriteHeading.numberOfLines = 0;
        self.favoriteHeading.accessibilityTraits |= UIAccessibilityTraitHeader;
        return self.favoriteHeading;
    }
    self.filter = [[UISegmentedControl alloc] initWithItems:@[NSLocalizedString(@"On Air", @"Playable podcasts"), NSLocalizedString(@"All Podcasts", @"Complete catalog")]];
    self.filter.selectedSegmentIndex = LWCatalogScopeAll;
    [self.filter.heightAnchor constraintEqualToConstant:LWFilterHeight].active = YES;
    [self.filter addTarget:self action:@selector(scopeChanged) forControlEvents:UIControlEventValueChanged];
    return LWFloatingControl(self.filter);
}

/// Match the Mac toolbar. A question mark stands for a guest, a plain person for an account without a photo.
- (void)updateAccountButton {
    if (!self.accountButton) return;
    LWAccountProfile *profile = self.account.profile;
    self.shownProfile = profile;
    LWCrossfade(self.navigationController.navigationBar);
    self.accountButton.image = [UIImage systemImageNamed:profile ? @"person.circle" : @"person.crop.circle.badge.questionmark"];
    self.accountButton.accessibilityLabel = profile ? LWSettingsText(@"Account", @"Opens the account sheet")
                                                    : LWSettingsText(@"Sign In", @"Account detail when signed out");
    [self loadAvatar];
}

/// A previous failure is retried only after a new catalog has arrived.
- (void)loadAvatar {
    [self.avatarRequest cancel];
    self.avatarRequest = nil;
    NSURL *url = self.shownProfile.avatarURL;
    if (!url) return;
    /// The loader can outlive this page.
    __weak typeof(self) weakSelf = self;
    self.avatarRequest = [LWArtworkLoader.shared loadURL:url pixels:LWAccountAvatarPixels revision:self.artworkRevision
                                                prefetch:NO completion:^(UIImage *photo) {
        if (!photo) return;
        LWCrossfade(weakSelf.navigationController.navigationBar);
        weakSelf.accountButton.image = LWToolbarPortrait(photo);
    }];
}

/**
 Settings keeps its row while the account sheet reports progress. Only another name redraws it.
 @param note Main queue transition of the shared account.
 */
- (void)accountChanged:(NSNotification *)note {
    if (self.shownProfile != self.account.profile) [self updateAccountButton];
    NSString *name = self.account.profile.username;
    if (self.accountName == name || [self.accountName isEqual:name]) return;
    self.accountName = name;
    if (self.accountRefresh) self.accountRefresh();
}

/**
 Opens the same account flow above the catalog or an open Settings sheet.
 @param presenter Visible controller without another presentation above it.
 */
- (void)presentAccountFrom:(UIViewController *)presenter {
    if (!self.account || presenter.presentedViewController) return;
    UINavigationController *sheet = [LWAccountViewController sheetWithSession:self.account appIcon:LWAboutViewController.appIcon ?: UIImage.new];
    [presenter presentViewController:sheet animated:LWMotionForView(presenter.view) != LWViewMotionNone completion:nil];
}

/// The toolbar opens the account directly without passing through Settings.
- (void)showAccount {
    if (self.tabBarController.presentedViewController) return;
    [self.searchField resignFirstResponder];
    [self presentAccountFrom:self];
}

/// Each tab opens a fresh sheet over its own navigation stack without replacing the catalog.
- (void)showSettings {
    if (!self.defaults || self.presentedViewController || self.tabBarController.presentedViewController) return;
    [self.searchField resignFirstResponder];
    [self presentViewController:self.settingsPage.settingsSheet animated:LWMotionForView(self.view) != LWViewMotionNone completion:nil];
}

/// Creates the Settings root whose account row this page keeps current.
- (LWSettingsViewController *)settingsPage {
    self.accountRefresh = nil;
    self.accountName = self.account.profile.username;
    /// The page retains the refresh callback, so these blocks must not retain the page.
    __weak typeof(self) weakSelf = self;
    LWSettingsAccountPresenter presentAccount = ^(UIViewController *presenter, dispatch_block_t refresh) {
        weakSelf.accountRefresh = refresh;
        [weakSelf presentAccountFrom:presenter];
    };
    /// The player reads the same domain, so a new volume policy applies without another object.
    NSUserDefaults *defaults = self.defaults;
    /// A destination is visible only once its service is available. Tones have no preview until the app bundles them.
    return [[LWSettingsViewController alloc] initWithDefaults:defaults
        username:^{ return weakSelf.account.profile.username; } presentAccount:self.account ? presentAccount : nil
        audio:^{ return [[LWAudioSettingsViewController alloc] initWithDefaults:defaults preview:nil]; }
        about:^{ return LWAboutViewController.new; }
        acknowledgments:^{ return [LWAboutViewController acknowledgmentsViewController]; }];
}

/// Place fixed filters above the scroll viewport so a refresh warning remains reachable from any row.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    /// UIKit keeps the first item at the trailing edge when the layout symbol changes.
    UIBarButtonItem *layoutButton = [[UIBarButtonItem alloc] initWithImage:nil style:UIBarButtonItemStylePlain target:self action:@selector(toggleLayout)];
    NSMutableArray<UIBarButtonItem *> *items = @[layoutButton].mutableCopy;
    if (self.catalogTab == LWCatalogTabPodcasts) {
        self.sortButton = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"arrow.up.arrow.down"] menu:nil];
        self.sortButton.accessibilityLabel = NSLocalizedString(@"Sort By", @"Opens the menu with the order of the podcasts");
        [self updateSortButton];
        [items addObject:self.sortButton];
    }
    if (self.defaults) {
        /// Detached previews have no preferences store and must not write app defaults.
        UIBarButtonItem *settings = [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"gearshape"]
            style:UIBarButtonItemStylePlain target:self action:@selector(showSettings)];
        settings.accessibilityLabel = LWSettingsText(@"Settings", @"Settings sheet title");
        [items addObject:settings];
        if (self.account) {
            self.accountButton = [[UIBarButtonItem alloc] initWithImage:nil style:UIBarButtonItemStylePlain target:self action:@selector(showAccount)];
            [items addObject:self.accountButton];
            [self updateAccountButton];
        }
    }
    self.navigationItem.rightBarButtonItems = items;
    [self updateLayoutButtonWithMotion:LWViewMotionNone];
    self.warning = [LWCatalogMessageView retryButtonWithTarget:self action:@selector(retryWarning)];
    if (@available(iOS 26.0, *)) {
        /// Text alone would be unreadable above a cover.
        UIButtonConfiguration *plain = self.warning.configuration;
        UIButtonConfiguration *glass = UIButtonConfiguration.glassButtonConfiguration;
        glass.title = plain.title;
        glass.subtitle = plain.subtitle;
        glass.subtitleLineBreakMode = plain.subtitleLineBreakMode;
        glass.titleAlignment = plain.titleAlignment;
        self.warning.configuration = glass;
    }
    /// The stack collapses the warning cleanly without modifying any row or its content offset.
    UIStackView *header = [[UIStackView alloc] initWithArrangedSubviews:@[self.scopeHeader, self.warning]];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    header.axis = UILayoutConstraintAxisVertical;
    self.header = header;
    UICollectionViewFlowLayout *layout = UICollectionViewFlowLayout.new;
    layout.minimumInteritemSpacing = LWGridGap;
    layout.minimumLineSpacing = LWRowGap;
    self.grid = [[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout];
    self.grid.translatesAutoresizingMaskIntoConstraints = NO;
    self.grid.backgroundColor = UIColor.clearColor;
    /// Covers scroll behind the system bar and the mini player. The inset keeps the last row reachable.
    self.grid.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    self.grid.alwaysBounceVertical = YES;
    self.grid.delegate = self;
    self.grid.dataSource = self;
    self.prefetches = NSMutableDictionary.new;
    self.grid.prefetchDataSource = self;
    self.grid.refreshControl = UIRefreshControl.new;
    [self.grid.refreshControl addTarget:self action:@selector(requestRefresh) forControlEvents:UIControlEventValueChanged];
    [self.grid registerClass:LWPodcastCell.class forCellWithReuseIdentifier:NSStringFromClass(LWPodcastCell.class)];
    [self.grid registerClass:LWCatalogSectionHeading.class forSupplementaryViewOfKind:UICollectionElementKindSectionHeader
         withReuseIdentifier:NSStringFromClass(LWCatalogSectionHeading.class)];
    [self.view addSubview:self.grid];
    [self.view addSubview:header];
    /// The tab bar draws the background of its iOS version over this content.
    [self setContentScrollView:self.grid forEdge:NSDirectionalRectEdgeBottom];
    /// Earlier systems keep the filter on a plain surface above the grid.
    NSLayoutYAxisAnchor *top = header.bottomAnchor;
    if (@available(iOS 26.0, *)) {
        top = self.view.topAnchor;
        [self setContentScrollView:self.grid forEdge:NSDirectionalRectEdgeTop];
        /// UIKit extends the soft edge below the navigation bar to the floating header.
        UIScrollEdgeElementContainerInteraction *edge = UIScrollEdgeElementContainerInteraction.new;
        edge.scrollView = self.grid;
        edge.edge = UIRectEdgeTop;
        [header addInteraction:edge];
    }
    /// Margins limit the remaining edges.
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    /// The search keyboard can temporarily shorten the viewport in either orientation.
    NSLayoutConstraint *bottom = [self.grid.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor];
    if (self.searchField) bottom.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:LWFilterInset],
        [header.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-LWFilterInset],
        [self.grid.topAnchor constraintEqualToAnchor:top],
        bottom,
        [self.grid.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [self.grid.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
    ]];
    if (self.searchField) {
        self.grid.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
        /// Without a keyboard the results continue behind the tab bar.
        self.view.keyboardLayoutGuide.usesBottomSafeArea = NO;
        /// Both results and the empty state's button remain reachable with the keyboard up.
        [self.grid.bottomAnchor constraintLessThanOrEqualToAnchor:self.view.keyboardLayoutGuide.topAnchor].active = YES;
    }
    [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class] withAction:@selector(textSizeChanged)];
    [self renderFromTop:NO];
}

/// Checks the current order in the menu and names it for VoiceOver.
- (void)updateSortButton {
    NSArray<NSString *> *titles = @[NSLocalizedString(@"Latest Activity", @"Sorts the podcasts"), NSLocalizedString(@"Alphabetical", @"Sorts the podcasts"),
                                    NSLocalizedString(@"Followers", @"Sorts the podcasts")];
    /// The page owns the button, and the button owns the menu.
    __weak typeof(self) weakSelf = self;
    NSMutableArray<UIAction *> *actions = NSMutableArray.new;
    for (NSInteger order = 0; order < LWActivityOrderCount; order++) {
        UIAction *action = [UIAction actionWithTitle:titles[order] image:nil identifier:nil handler:^(UIAction *sender) { [weakSelf sortBy:order]; }];
        action.state = order == self.sortOrder ? UIMenuElementStateOn : UIMenuElementStateOff;
        [actions addObject:action];
    }
    self.sortButton.menu = [UIMenu menuWithTitle:self.sortButton.accessibilityLabel ?: @"" image:nil identifier:nil
                                         options:UIMenuOptionsSingleSelection children:actions];
    self.sortButton.accessibilityValue = titles[self.sortOrder];
}

/**
 Sorts both segments and begins at the start of the list, as every other deliberate change does.
 @param order The listener's choice. The current one leaves the reading position alone.
 */
- (void)sortBy:(LWActivityOrder)order {
    if (order == self.sortOrder) return;
    self.sortOrder = order;
    [LWActivitySections storeOrder:order inDefaults:self.defaults];
    [self updateSortButton];
    [self renderFromTop:YES];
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
    for (LWCatalogSectionHeading *heading in self.visibleHeadings) [heading finishLayoutTransition];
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
    for (LWCatalogSectionHeading *heading in self.visibleHeadings) [heading animateArrival];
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

/// Returns the content position directly below the floating header. Zero is the start of the catalog.
- (CGFloat)readingOffset {
    return self.grid.contentOffset.y + self.grid.adjustedContentInset.top;
}

/// The header's height can change with the warning or text size. The covers below it move along.
- (void)updateHeaderInset {
    if (@available(iOS 26.0, *)) {
        CGFloat height = CGRectGetHeight(self.header.frame);
        UIEdgeInsets insets = self.grid.contentInset;
        CGFloat change = height - insets.top;
        if (change == 0) return;
        CGFloat offset = self.grid.contentOffset.y;
        insets.top = height;
        self.grid.contentInset = insets;
        self.grid.contentOffset = CGPointMake(0, offset - change);
    }
}

/**
 A list item can share its grid row with two earlier podcasts, even across a reorder.
 @returns Visible paths in reading order with the current layout anchor first when still visible.
 */
- (NSArray<NSIndexPath *> *)anchorCandidates {
    /// A removed anchor falls through to the next surviving visible item.
    NSMutableArray<NSIndexPath *> *visible = self.grid.indexPathsForVisibleItems.mutableCopy;
    [visible sortUsingSelector:@selector(compare:)];
    /// Covers that merely shine through the header are no reading position.
    CGFloat top = self.readingOffset;
    NSIndexSet *readable = [visible indexesOfObjectsPassingTest:^BOOL(NSIndexPath *path, NSUInteger index, BOOL *stop) {
        return CGRectGetMaxY([self.grid layoutAttributesForItemAtIndexPath:path].frame) > top;
    }];
    if (readable.count) visible = [visible objectsAtIndexes:readable].mutableCopy;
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
    CGFloat offset = self.readingOffset;
    CGFloat displacement = anchor ? [self.grid layoutAttributesForItemAtIndexPath:anchor].frame.origin.y - offset : 0;
    self.showsList = !self.showsList;
    [self.defaults setBool:self.showsList forKey:LWListPreference];
    [self.grid.collectionViewLayout invalidateLayout];
    [self.grid layoutIfNeeded];
    /// At the very top only the first podcast needs no correction.
    if (anchor && (offset > 0 || [self channelAtIndexPath:anchor] != self.rows.firstObject)) [self restoreAnchor:anchor displacement:displacement];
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
    self.restoredOffset = nil;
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

/**
 Return dismisses the keyboard. Results already reflect the latest text.
 @param textField The search field.
 @returns `YES` to accept the key.
 */
- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

/// The empty results button clears the same field as the built-in clear control.
- (void)clearSearch {
    self.searchField.text = @"";
    [self scopeChanged];
}

/// An explicit All Podcasts request leaves an empty scope and selects the full catalog.
- (void)showAll {
    if (self.catalogTab == LWCatalogTabFavorites) {
        /// The Podcasts tab can still have a detail page on its stack.
        UINavigationController *stack = (UINavigationController *)self.tabBarController.viewControllers[LWCatalogTabPodcasts];
        LWCatalogViewController *page = (LWCatalogViewController *)stack.viewControllers.firstObject;
        [page loadViewIfNeeded];
        [stack popToRootViewControllerAnimated:NO];
        if (page.filter.selectedSegmentIndex != LWCatalogScopeAll) [page showAll];
        LWCrossfade(self.tabBarController.view);
        self.tabBarController.selectedIndex = LWCatalogTabPodcasts;
        return;
    }
    self.filter.selectedSegmentIndex = LWCatalogScopeAll;
    [self scopeChanged];
}

/// Pending favorites have their own retry. Pull to refresh still requests the public catalog.
- (void)retryWarning {
    if (self.favorites.saveError) [self.favorites retry];
    else [self requestRefresh];
}

/**
 Subscription changes can remove the last favorite or arrive while another tab shows its details.
 @param note Publication from this scene's selection only.
 */
- (void)favoritesChanged:(NSNotification *)note {
    if (self.isViewLoaded && self.catalog.liveChannels) [self renderFromTop:NO];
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
 Clear the previous listener's warning without announcing a new catalog or retrying artwork.
 @param note Local sign-out or successful login on the main queue.
 */
- (void)listenerChanged:(NSNotification *)note {
    self.failed = self.users.sessionRecoveryError != nil || self.catalog.lastError != nil;
    self.retrying = NO;
    if (!self.isViewLoaded) return;
    [self.grid.refreshControl endRefreshing];
    [self renderFromTop:NO];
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
    if (fresh && self.accountButton.image.isSymbolImage) [self loadAvatar];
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
 @param note Count change delivered after the model changes.
 */
- (void)updated:(NSNotification *)note {
    if (!self.isViewLoaded || !self.catalog.liveChannels) return;
    if ([note.name isEqual:LWChannelFollowerCountUpdatedNotification]) {
        [self renderFromTop:NO];
        return;
    }
    /// An absent identifier invalidates every visible count.
    NSString *identifier = note.userInfo[kUserInfoChannelIdKey];
    /// The count can belong to any registration of the podcast on screen.
    identifier = [self.catalog podcastWithId:identifier].channelId ?: identifier;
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
        if (path && [self channelAtIndexPath:path]) [self configureCell:cell atIndexPath:path];
    }
}

/**
 Reads all published podcasts together and dissolves changes that affect the viewport.
 @param reset A deliberate filter change starts at the top. Publications preserve the reading position.
 */
- (void)renderFromTop:(BOOL)reset {
    /// `liveChannels` is `nil` until the first successful fetch, including when no one is streaming.
    BOOL loaded = self.catalog.liveChannels != nil;
    /// The manager owns playability on both platforms, and the order of the favorites and the search results.
    NSSet *selection = self.catalogTab == LWCatalogTabFavorites ? self.favorites.channelIDs : nil;
    NSDictionary *sections = loaded ? [self.catalog channelsMatchingSearchTerm:self.searchField.text favoriteIDs:selection] : nil;
    NSArray *live = sections[@(LWChannelSectionLive)] ?: @[];
    /// The count always includes both groups regardless of the visible segment.
    NSArray *all = [live arrayByAddingObjectsFromArray:sections[@(LWChannelSectionOffline)] ?: @[]];
    /// No total is advertised before the first result.
    NSString *total = loaded ? [[NSString alloc] initWithFormat:NSLocalizedString(@"All Podcasts (%ld)", @"Total enabled podcasts") locale:LWAppLanguage.locale, (long)all.count] : NSLocalizedString(@"All Podcasts", @"Complete catalog");
    /// Structural changes dissolve together. Frequent count updates stay local to the changed cells.
    NSArray<NSArray<LWChannel *> *> *groups = @[all];
    if (self.filter) {
        groups = [self activityGroupsOfCatalog:sections ?: @{}];
        if (self.filter.selectedSegmentIndex == LWCatalogScopeOnAir) groups = @[groups[LWActivitySectionOnAir]];
    }
    /// A failed save takes precedence while both operations are waiting for retry.
    BOOL saveFailed = self.favorites.saveError != nil;
    BOOL hideWarning = !(loaded && (self.failed || saveFailed));
    NSString *explanation = saveFailed ? LWCatalogMessageView.favoriteFailure : NSLocalizedString(@"Couldn’t refresh podcasts.", @"Previous catalog remains available");
    BOOL sameOrder = [self.groups isEqualToArray:groups];
    /// A publication can change artwork URLs even when the podcast order stays the same.
    [self cancelAllPrefetches];
    if (reset || self.warning.hidden != hideWarning || !sameOrder || self.message) {
        [self finishLayoutTransition];
        LWCrossfade(self.view);
    } else if (!hideWarning && ![self.warning.configuration.subtitle isEqual:explanation]) {
        LWCrossfade(self.warning);
    } else if (self.filter && ![[self.filter titleForSegmentAtIndex:LWCatalogScopeAll] isEqualToString:total]) {
        LWCrossfade(self.filter);
    }
    [self.filter setTitle:total forSegmentAtIndex:LWCatalogScopeAll];
    self.favoriteHeading.hidden = !all.count;
    self.favoriteHeading.accessibilityValue = @(all.count).stringValue;
    /// Use a fresh configuration to keep the warning's spoken and visible reasons in sync.
    UIButtonConfiguration *warning = self.warning.configuration;
    warning.subtitle = explanation;
    self.warning.configuration = warning;
    self.warning.hidden = hideWarning;
    self.warning.enabled = saveFailed ? !self.users.isRecoveringSession : !self.retrying;
    if (reset) {
        self.layoutAnchor = nil;
        self.grid.contentOffset = CGPointMake(0, -self.grid.adjustedContentInset.top);
    }
    if (sameOrder) {
        self.groups = groups;
        [self bindVisibleCellsForIdentifier:nil];
    } else {
        [self replaceGroups:groups];
    }
    [self updateDetails];
    [self.message removeFromSuperview];
    self.message = nil;
    self.grid.hidden = !self.rows.count;
    if (self.rows.count) return;
    /// Keep a successful empty list distinct from a failed first request.
    LWCatalogMessage reason = all.count ? LWCatalogMessageNoLive : LWCatalogMessageEmpty;
    if (!loaded) reason = self.failed && !self.retrying ? LWCatalogMessageUnavailable : LWCatalogMessageLoading;
    else if (self.catalogTab == LWCatalogTabFavorites) reason = LWCatalogMessageNoFavorites;
    else if ([self.searchField.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) reason = LWCatalogMessageNoResults;
    /// Only a network or catalog failure needs a new request.
    SEL action = @selector(requestRefresh);
    if (reason == LWCatalogMessageNoLive || reason == LWCatalogMessageNoFavorites) action = @selector(showAll);
    if (reason == LWCatalogMessageNoResults) action = @selector(clearSearch);
    self.message = [[LWCatalogMessageView alloc] initWithMessage:reason target:self action:action];
    self.message.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.message];
    /// Centered text and its button stay above the bars. The keyboard shortens the grid further.
    NSLayoutConstraint *bottom = [self.message.bottomAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.bottomAnchor];
    bottom.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        bottom,
        [self.message.topAnchor constraintEqualToAnchor:self.header.bottomAnchor],
        [self.message.bottomAnchor constraintLessThanOrEqualToAnchor:self.grid.bottomAnchor],
        [self.message.leadingAnchor constraintEqualToAnchor:self.grid.leadingAnchor],
        [self.message.trailingAnchor constraintEqualToAnchor:self.grid.trailingAnchor]
    ]];
}

/// Divides the complete catalog into the sections both apps share, in the chosen order.
- (NSArray<NSArray<LWChannel *> *> *)activityGroupsOfCatalog:(NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)catalog {
    NSDictionary<NSNumber *, NSArray<LWChannel *> *> *sections = [LWActivitySections sectionsForCatalog:catalog now:NSDate.date order:self.sortOrder];
    NSMutableArray *groups = NSMutableArray.new;
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) [groups addObject:sections[@(section)]];
    return groups;
}

- (void)setGroups:(NSArray<NSArray<LWChannel *> *> *)groups {
    _groups = groups.copy;
    _rows = [groups valueForKeyPath:@"@unionOfArrays.self"];
}

/// Only the complete catalog has headings.
- (BOOL)hasHeadings {
    return self.groups.count > 1;
}

/**
 Leaves out the podcasts behind a collapsed heading.
 @param section UIKit section of the selected scope.
 @returns The podcasts UIKit may ask for, in order.
 */
- (NSArray<LWChannel *> *)shownPodcastsInSection:(NSInteger)section {
    if ((NSUInteger)section >= self.groups.count) return @[];
    return self.hasHeadings && [self.collapsedSections containsIndex:section] ? @[] : self.groups[section];
}

/**
 Resolves a position that UIKit can keep longer than the catalog does.
 @param path Current or former position.
 @returns The podcast shown there, or `nil`.
 */
- (LWChannel *)channelAtIndexPath:(NSIndexPath *)path {
    NSArray<LWChannel *> *podcasts = [self shownPodcastsInSection:path.section];
    return (NSUInteger)path.item < podcasts.count ? podcasts[path.item] : nil;
}

/// Returns where a podcast is shown, or `nil` while it is absent or behind a collapsed heading.
- (NSIndexPath *)indexPathOfChannel:(LWChannel *)channel {
    for (NSInteger section = 0; section < (NSInteger)self.groups.count; section++) {
        NSUInteger item = [[self shownPodcastsInSection:section] indexOfObject:channel];
        if (item != NSNotFound) return [NSIndexPath indexPathForItem:item inSection:section];
    }
    return nil;
}

/**
 Retains the first surviving visible podcast and its position within the viewport when the order changes.
 @param groups The complete new sections for this scope, possibly empty.
 */
- (void)replaceGroups:(NSArray<NSArray<LWChannel *> *> *)groups {
    /// A short grid can fit entirely at the top while keeping a list anchor.
    CGFloat offset = self.readingOffset;
    /// Paths and frames still describe the previous order.
    NSArray<NSIndexPath *> *candidates = offset > 0 || self.layoutAnchor ? self.anchorCandidates : @[];
    NSMutableArray<LWChannel *> *podcasts = NSMutableArray.new;
    NSMutableArray<NSNumber *> *sections = NSMutableArray.new;
    /// Preserve fractional scrolling through the top row.
    NSMutableArray<NSNumber *> *displacements = NSMutableArray.new;
    for (NSIndexPath *path in candidates) {
        LWChannel *podcast = [self channelAtIndexPath:path];
        if (!podcast) continue;
        [podcasts addObject:podcast];
        [sections addObject:@(path.section)];
        [displacements addObject:@([self.grid layoutAttributesForItemAtIndexPath:path].frame.origin.y - offset)];
    }
    self.groups = groups;
    /// A show that starts or ends changes its section and must not take the viewport along.
    NSIndexPath *destination = nil;
    CGFloat displacement = 0;
    for (NSUInteger index = 0; index < podcasts.count; index++) {
        NSIndexPath *path = [self indexPathOfChannel:podcasts[index]];
        BOOL stays = path && path.section == sections[index].integerValue;
        if (!path || (destination && !stays)) continue;
        destination = path;
        displacement = displacements[index].doubleValue;
        if (stays) break;
    }
    self.layoutAnchor = destination;
    [self.grid reloadData];
    if (!destination) return;
    [self.view layoutIfNeeded];
    [self restoreAnchor:destination displacement:displacement];
}

/**
 Keeps the anchor visible even if the new row is shorter than the clipped part of the old one.
 @param path Surviving item in the new layout.
 @param displacement Previous row top relative to the lower edge of the header.
 */
- (void)restoreAnchor:(NSIndexPath *)path displacement:(CGFloat)displacement {
    CGRect frame = [self.grid layoutAttributesForItemAtIndexPath:path].frame;
    if (-displacement >= CGRectGetHeight(frame)) displacement = 0;
    CGFloat start = -self.grid.adjustedContentInset.top;
    CGFloat target = CGRectGetMinY(frame) - displacement + start;
    /// Never manufacture overscroll for short lists.
    CGFloat limit = self.grid.contentSize.height + self.grid.adjustedContentInset.bottom - CGRectGetHeight(self.grid.bounds);
    self.grid.contentOffset = CGPointMake(0, MAX(start, MIN(limit, target)));
}

/**
 A broadcast can move between sections while a refresh is pending. Keep the current scope and anchor.
 @param note Main queue state change from the catalog or a playback restriction from this scene.
 */
- (void)availabilityChanged:(NSNotification *)note {
    if (!self.isViewLoaded || !self.catalog.liveChannels) return;
    if (note.object == self.catalog) [self renderFromTop:NO];
    else [self updateDetails];
}

/// A podcast that goes offline can leave the live segment while remaining available in details.
- (void)updateDetails {
    if (!self.details) return;
    /// Lookup ignores the current filter and follows the original catalog identity.
    LWChannel *channel = [self.catalog podcastWithId:self.details.channelID];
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
    [details showChannel:channel favorite:[self follows:channel] listen:self.listenAction favorites:self.favorites];
}

/**
 Resolves the latest local decision, including for stand-alone read-only catalog previews.
 @param channel Published podcast at the bound identity.
 @returns Whether to show and announce the thumb.
 */
- (BOOL)follows:(LWChannel *)channel {
    return self.favorites ? [channel isFollowedInChannelIds:self.favorites.channelIDs] : [self.users.currentUser isSubscribedToChannel:channel];
}

/// The collection already excludes the safe area. Returns the row width inside both margins.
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
    [self updateHeaderInset];
    if (self.restoredOffset && self.view.window) {
        [self.grid layoutIfNeeded];
        CGPoint offset = self.restoredOffset.CGPointValue;
        if (CGPointEqualToPoint(self.grid.contentOffset, offset)) {
            self.restoredOffset = nil;
        } else {
            /// The large title collapses in response and moves the list once more, so another pass confirms the position.
            self.grid.contentOffset = offset;
            [self.view setNeedsLayout];
        }
    }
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
        if (![self channelAtIndexPath:path] || self.prefetches[path]) continue;
        self.prefetches[path] = [LWArtworkView prefetchChannel:[self channelAtIndexPath:path] pixels:pixels revision:self.artworkRevision];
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
    LWChannel *channel = [self channelAtIndexPath:path];
    cell.cover.artwork.pixelLimit = self.artworkPixels;
    [cell showChannel:channel favorite:[self follows:channel]
                 list:self.showsList revision:self.artworkRevision];
    [self cancelPrefetchAtIndexPath:path];
}

/// Empty sections stay in place, so their positions always match `LWActivitySection`.
- (NSInteger)numberOfSectionsInCollectionView:(UICollectionView *)collectionView {
    return self.groups.count;
}

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return [self shownPodcastsInSection:section].count;
}

/// Width comes from the safe viewport after rotation. Height includes both scalable captions.
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (self.showsList) return CGSizeMake(self.rowWidth, [LWPodcastCell listHeightForTraits:collectionView.traitCollection]);
    CGFloat edge = self.gridEdge;
    return CGSizeMake(edge, edge + [LWPodcastCell captionHeightForTraits:collectionView.traitCollection]);
}

/// Badges reach above the first row. A section without podcasts takes no space at all.
- (UIEdgeInsets)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout insetForSectionAtIndex:(NSInteger)section {
    if (!self.hasHeadings) return UIEdgeInsetsMake(LWGridTop, LWGridInset, LWGridGap, LWGridInset);
    if (![self shownPodcastsInSection:section].count) return UIEdgeInsetsZero;
    return UIEdgeInsetsMake(LWBadgeOverhang, LWGridInset, LWGridGap, LWGridInset);
}

/// An empty section has no heading. A collapsed one keeps it.
- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout referenceSizeForHeaderInSection:(NSInteger)section {
    if (!self.hasHeadings || !self.groups[section].count) return CGSizeZero;
    CGFloat width = CGRectGetWidth(collectionView.bounds);
    CGFloat height = [LWCatalogSectionHeading heightForTitle:[self titleOfSection:section] period:[self periodOfSection:section] count:self.groups[section].count
                                                 collapsible:[LWActivitySections canCollapseSection:section] width:width traits:collectionView.traitCollection];
    return CGSizeMake(width, height);
}

- (NSString *)titleOfSection:(LWActivitySection)section {
    switch (section) {
        case LWActivitySectionOnAir:   return NSLocalizedString(@"On Air Now", @"Heading above all podcasts that are live");
        case LWActivitySectionRecent:  return NSLocalizedString(@"Recently on Air", @"Heading above podcasts active within the last 30 days");
        case LWActivitySectionEarlier: return NSLocalizedString(@"A While Ago", @"Heading above podcasts active within the last year");
        case LWActivitySectionSilent:  return NSLocalizedString(@"Silent for over a Year", @"Heading above podcasts without any activity for a year");
    }
    return @"";
}

/// Returns the time span below a title, or `nil` where the title says enough.
- (NSString *)periodOfSection:(LWActivitySection)section {
    if (section == LWActivitySectionRecent) return NSLocalizedString(@"last 30 days", @"Period below the heading Recently on Air");
    if (section == LWActivitySectionEarlier) return NSLocalizedString(@"30 days to 1 year", @"Period below the heading A While Ago");
    return nil;
}

- (UICollectionReusableView *)collectionView:(UICollectionView *)collectionView viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)indexPath {
    LWCatalogSectionHeading *heading = [collectionView dequeueReusableSupplementaryViewOfKind:kind
        withReuseIdentifier:NSStringFromClass(LWCatalogSectionHeading.class) forIndexPath:indexPath];
    [UIView performWithoutAnimation:^{ [self configureHeading:heading inSection:indexPath.section]; }];
    return heading;
}

/**
 Binds the title, its period, the complete count and, where the listener can collapse the section, its state.
 @param heading New or visible heading.
 @param section Activity section it belongs to.
 */
- (void)configureHeading:(LWCatalogSectionHeading *)heading inSection:(NSInteger)section {
    NSString *title = [self titleOfSection:section];
    NSString *period = [self periodOfSection:section];
    NSUInteger count = self.groups[section].count;
    if (![LWActivitySections canCollapseSection:section]) {
        [heading showTitle:title period:period count:count];
        return;
    }
    [heading showTitle:title period:period count:count expanded:![self.collapsedSections containsIndex:section]];
    __weak typeof(self) weakSelf = self;
    heading.toggle = ^{ [weakSelf toggleSection:section]; };
}

- (NSArray<LWCatalogSectionHeading *> *)visibleHeadings {
    return (NSArray<LWCatalogSectionHeading *> *)[self.grid visibleSupplementaryViewsOfKind:UICollectionElementKindSectionHeader];
}

/// Read the motion preference on every tap, like the layout switch.
- (void)toggleSection:(LWActivitySection)section {
    [self toggleSection:section withMotion:LWMotionForView(self.grid)];
}

/**
 Expands or collapses a section and remembers the choice. The heading keeps its place, its identity and VoiceOver its focus.
 @param section Activity section whose heading was tapped.
 @param motion Current UIKit policy. Only full motion lets the covers slide in and out.
 */
- (void)toggleSection:(LWActivitySection)section withMotion:(LWViewMotion)motion {
    if (!self.hasHeadings) return;
    [self finishLayoutTransition];
    /// A pending publication has to reach UIKit before the counts change again.
    [self.view layoutIfNeeded];
    /// Index paths of this section are about to lose their meaning.
    [self cancelAllPrefetches];
    if (self.layoutAnchor.section == section) self.layoutAnchor = nil;
    NSMutableArray<NSIndexPath *> *paths = NSMutableArray.new;
    for (NSUInteger item = 0; item < self.groups[section].count; item++) {
        [paths addObject:[NSIndexPath indexPathForItem:item inSection:section]];
    }
    dispatch_block_t change = ^{
        [self.grid performBatchUpdates:^{
            self.collapsedSections = [LWActivitySections sectionsAfterTogglingSection:section inCollapsed:self.collapsedSections defaults:self.defaults];
            if ([self.collapsedSections containsIndex:section]) [self.grid deleteItemsAtIndexPaths:paths];
            else [self.grid insertItemsAtIndexPaths:paths];
        } completion:nil];
    };
    LWCatalogSectionHeading *heading = (LWCatalogSectionHeading *)[self.grid supplementaryViewForElementKind:UICollectionElementKindSectionHeader
        atIndexPath:[NSIndexPath indexPathForItem:0 inSection:section]];
    dispatch_block_t turn = ^{ if (heading) [self configureHeading:heading inSection:section]; };
    if (motion == LWViewMotionMove) {
        change();
        [UIView animateWithDuration:LWFadeDuration animations:turn];
    } else {
        if (motion == LWViewMotionFade) LWApplyFade(self.grid);
        [UIView performWithoutAnimation:^{ change(); turn(); }];
    }
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, heading.button);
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
    if (![self channelAtIndexPath:indexPath]) return;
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
    [self showDetailsForChannel:[self channelAtIndexPath:indexPath] animated:YES];
}

/// Only a page with a shared selection can change favorites.
- (UIContextMenuConfiguration *)collectionView:(UICollectionView *)collectionView
    contextMenuConfigurationForItemsAtIndexPaths:(NSArray<NSIndexPath *> *)indexPaths point:(CGPoint)point {
    NSIndexPath *path = indexPaths.firstObject;
    LWChannel *channel = indexPaths.count == 1 ? [self channelAtIndexPath:path] : nil;
    if (!channel || !self.favorites) return nil;
    __weak typeof(self) weakSelf = self;
    return [UIContextMenuConfiguration configurationWithIdentifier:channel.channelId previewProvider:nil
                                                    actionProvider:^UIMenu *(NSArray<UIMenuElement *> *suggested) {
        return [weakSelf menuForChannel:channel];
    }];
}

/**
 Keeps the badges whole, because they reach beyond the edge of the cell and the system cuts there.
 @param path Position of the podcast under the finger.
 @returns The lifted cell without a background, or `nil` once the cell has scrolled away.
 */
- (UITargetedPreview *)previewForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = [self.grid cellForItemAtIndexPath:path];
    if (!cell.window) return nil;
    UIPreviewParameters *parameters = UIPreviewParameters.new;
    parameters.backgroundColor = UIColor.clearColor;
    parameters.visiblePath = [UIBezierPath bezierPathWithRect:CGRectInset(cell.bounds, -LWBadgeOverhang, -LWBadgeOverhang)];
    /// The enlarged area is empty around the cover and must not cast a shadow of its own.
    parameters.shadowPath = UIBezierPath.bezierPath;
    return [[UITargetedPreview alloc] initWithView:cell parameters:parameters];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)collectionView contextMenuConfiguration:(UIContextMenuConfiguration *)configuration
    highlightPreviewForItemAtIndexPath:(NSIndexPath *)indexPath {
    return [self previewForItemAtIndexPath:indexPath];
}

- (UITargetedPreview *)collectionView:(UICollectionView *)collectionView contextMenuConfiguration:(UIContextMenuConfiguration *)configuration
    dismissalPreviewForItemAtIndexPath:(NSIndexPath *)indexPath {
    return [self previewForItemAtIndexPath:indexPath];
}

/**
 Starts a podcast that is on air and offers the one action that reverses its favorite state.
 @param channel Podcast under the finger.
 @returns A menu without a title of its own.
 */
- (UIMenu *)menuForChannel:(LWChannel *)channel {
    BOOL favorite = [self follows:channel];
    __weak typeof(self) weakSelf = self;
    UIAction *action = [UIAction actionWithTitle:[LWPodcastCover actionTitleForFavorite:favorite] image:[LWPodcastCover thumbForFavorite:favorite]
                                      identifier:nil handler:^(UIAction *sender) {
        /// Another device can make the same change while the menu is open. Toggling then would undo it.
        /// A registration can join the podcast meanwhile, so the current one decides.
        LWChannel *podcast = [weakSelf.catalog podcastWithId:channel.channelId] ?: channel;
        if ([weakSelf follows:podcast] == favorite) [weakSelf.favorites toggleChannel:podcast];
    }];
    UIAction *playback = channel.isLive && self.listenAction ? self.listenAction(channel) : nil;
    return [UIMenu menuWithChildren:playback ? @[playback, action] : @[action]];
}

- (void)showDetailsForChannel:(LWChannel *)channel animated:(BOOL)animated {
    /// A link can reach a tab whose page has never been displayed.
    [self loadViewIfNeeded];
    [self.searchField resignFirstResponder];
    if (self.details && self.navigationController.topViewController == self.details &&
        [self.details.channelID isEqual:channel.channelId]) return;
    /// The navigation stack owns the page while visible.
    LWPodcastDetailsViewController *details = LWPodcastDetailsViewController.new;
    self.details = details;
    [self configureDetails:details channel:channel];
    /// Details of another podcast give way, so Back always returns to the catalog.
    if (self.navigationController.topViewController == self) [self.navigationController pushViewController:details animated:animated];
    else [self.navigationController setViewControllers:@[self, details] animated:animated];
}

@end

@implementation LWCatalogTabs (Language)

- (void)reloadLanguage {
    LWCrossfade(self.view);
    NSUInteger selected = self.selectedIndex;
    NSArray<UINavigationController *> *previous = self.viewControllers;
    LWCatalogViewController *root = [(LWCatalogViewController *)previous.firstObject.viewControllers.firstObject successor];
    NSArray<UINavigationController *> *stacks = root.catalogStacks;
    self.delegate = root;
    self.viewControllers = stacks;
    self.selectedIndex = selected;
    for (NSUInteger index = 0; index < stacks.count; index++) {
        [(LWCatalogViewController *)stacks[index].viewControllers.firstObject adoptStateOfPage:previous[index].viewControllers.firstObject];
    }
    if (self.player) {
        [LWCatalogViewController observePlayer:self.player inStacks:stacks];
        [self.mini removeFromSuperview];
        [self attachPlayer:self.player favorites:self.favorites];
    }
    /// The choice itself is made on this page, which stays open in the new language.
    UINavigationController *sheet = (UINavigationController *)self.presentedViewController;
    if (![sheet isKindOfClass:UINavigationController.class] || ![sheet.topViewController isKindOfClass:LWLanguageViewController.class]) return;
    LWCrossfade(sheet.view);
    LWSettingsViewController *settings = [(LWCatalogViewController *)stacks[selected].viewControllers.firstObject settingsPage];
    [sheet setViewControllers:@[settings, settings.languagePage] animated:NO];
}

@end
