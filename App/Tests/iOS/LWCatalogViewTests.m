#import <XCTest/XCTest.h>

#if DEBUG
#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "LWCatalogSectionHeading.h"
#import "LWActivitySections.h"
#import "LWChannel+PodcastText.h"
#import "LWAppLanguage.h"
#import "LWPodcastCell.h"
#import "LWPodcastPresentation.h"
#import "LWPodcastCover.h"
#import "LWPodcastDetailsViewController.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWLiveQueryClient.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"
#import "LWArtworkView.h"
#import "LWArtworkLoader.h"
#import "LWLivePlayer.h"
#import "LWPlaybackSession_Private.h"
#import "LWPlayerPanel.h"
#import "LWFullPlayerViewController.h"

/// Test-only factory from `LWLivePlayerTests` intercepts every playlist and stream before transport.
FOUNDATION_EXPORT LWLivePlayer *LWOfflineCatalogPlayer(LWChannelManager *catalog, NSUserDefaults *defaults);

/// Inspect the actual accessory and create the presentation without presenting a system window.
@interface UITabBarController (ViewTesting)
@property (nonatomic, readonly) LWPlayerPanel *mini;
@property (nonatomic, readonly) LWFullPlayerViewController *fullPlayer;
@end

/// The compact presentation announces the audience with the expand action.
@interface LWPlayerPanel (ViewTesting)
@property (nonatomic, readonly) UIButton *open;
@end

/// Check both the visible and spoken states against details.
@interface LWFullPlayerViewController (ViewTesting)
@property (nonatomic, readonly) UIButton *thumb;
@property (nonatomic, readonly) UIButton *retry;
@property (nonatomic, readonly) LWPodcastCover *cover;
@property (nonatomic, readonly) UILabel *listeners;
@property (nonatomic, readonly) LWStateBadge *badge;
@property (nonatomic, readonly) BOOL followed;
@end

/// Inspect real subscriptions without providing a remote source to the preview catalog.
@protocol LWObservedPrefetch <LWArtworkPrefetch>
/// Decoded edge selected at the time UIKit requested this row.
@property (nonatomic, readonly) NSUInteger pixels;
/// Catalog generation inherited by a new request.
@property (nonatomic, readonly) NSUInteger revision;
/// Remains true after the controller drops its reference.
@property (nonatomic, readonly) BOOL canceled;
@end

/// Exercise real views in the hostless test bundle without a window or network.
@interface LWCatalogViewController (ViewTesting)
+ (instancetype)previewForMode:(NSString *)mode;
/**
 Exercise both motion policies without changing device preferences or creating a window.
 @param motion Policy supplied by the navigation action in the app.
 */
- (void)switchLayoutWithMotion:(LWViewMotion)motion;
/**
 Exercise the snapshot mask without a window or a running display link.
 @param origins Interrupted cover frames in controller coordinates, keyed by podcast ID.
 @param outgoing Detached view standing in for the captured viewport.
 */
- (void)animateCoversFrom:(NSDictionary<NSString *, NSValue *> *)origins outgoing:(UIView *)outgoing;
@property (nonatomic, readonly) LWChannelManager *catalog;
@property (nonatomic, readonly) LWUserManager *users;
@property (nonatomic, readonly) UICollectionView *grid;
/// Content position directly below the header, independent of the system version.
@property (nonatomic, readonly) CGFloat readingOffset;
/// Retain a token across cancellation to distinguish cancellation from dictionary removal.
@property (nonatomic, readonly) NSDictionary<NSIndexPath *, id<LWObservedPrefetch>> *prefetches;
@property (nonatomic, readonly) UISegmentedControl *filter;
@property (nonatomic, readonly) UISearchTextField *searchField;
@property (nonatomic, readonly) UILabel *favoriteHeading;
@property (nonatomic, readonly) UIButton *warning;
@property (nonatomic, readonly) LWCatalogMessageView *message;
@property (nonatomic, readonly) NSArray<LWChannel *> *rows;
@property (nonatomic, readonly) NSArray<NSArray<LWChannel *> *> *groups;
/// Set before the view loads. The preview podcasts have no activity dates, and most tests rely on their followers.
@property (nonatomic) LWActivityOrder sortOrder;
/// Exercise every motion policy without a window.
- (void)toggleSection:(LWActivitySection)section withMotion:(LWViewMotion)motion;
- (NSIndexPath *)indexPathOfChannel:(LWChannel *)channel;
- (void)adoptStateOfPage:(LWCatalogViewController *)page;
- (BOOL)follows:(LWChannel *)channel;
- (UIMenu *)menuForChannel:(LWChannel *)channel;
@end

/**
 Moves the catalog without a gesture.
 @param page Catalog with a finished layout.
 @param offset Content position to place directly below the header.
 */
static void LWScroll(LWCatalogViewController *page, CGFloat offset) {
    page.grid.contentOffset = CGPointMake(0, offset - page.grid.adjustedContentInset.top);
}

@interface LWChannelManager (ViewTesting)
- (instancetype)initSingleton;
- (void)handleLiveQueryEvent:(LWLiveQueryEvent)event forChannelObject:(NSDictionary *)object;
- (void)takeFetchedObjects:(NSArray *)objects error:(NSError *)error;
@end

/// Run the production LiveQuery and refresh paths with an isolated listener and no Parse query.
@interface LWBroadcastCatalog : LWChannelManager
/// The detached preview owns a local guest with known favorites.
@property (nonatomic, strong) LWUserManager *users;
/// Count every request, including an unexpected retry or catch-up.
@property (nonatomic) NSUInteger requests;
@end

@implementation LWBroadcastCatalog
- (LWUserManager *)userManager { return self.users; }
/// Foreground and background transitions must never connect or disconnect the shared socket.
- (LWLiveQueryClient *)liveClient { return nil; }
/// The test supplies the result synchronously through `takeFetchedObjects:error:` after the event.
- (void)fetchChannels:(PFQueryArrayResultBlock)completion { self.requests++; }

/**
 Deliver a state transition through the subscription handler and fail its normal refresh.
 @param state Explicit broadcast state of the selected fixture.
 @param channel Published identity whose Parse fields must survive the failure.
 */
- (void)announce:(NSString *)state forChannel:(LWChannel *)channel {
    [self handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:channel.channelId, LWChannelFieldState:state}];
    NSError *failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self takeFetchedObjects:nil error:failure];
}
@end

@interface LWPodcastDetailsViewController (ViewTesting)
@property (nonatomic, readonly) UITextView *name;
@property (nonatomic, readonly) UITextView *creator;
@property (nonatomic, readonly) UITextView *summary;
@property (nonatomic, readonly) UIStackView *links;
@property (nonatomic, readonly) UIVisualEffectView *linkPanel;
@property (nonatomic, readonly) UIStackView *actions;
@property (nonatomic, readonly) UIButton *retry;
@property (nonatomic, readonly) UILabel *audience;
@property (nonatomic, readonly) UIView *lastActivity;
@property (nonatomic, readonly) UIView *activitySeparator;
@property (nonatomic, readonly) LWPodcastCover *cover;
@property (nonatomic, readonly) LWStateBadge *badge;
@property (nonatomic, readonly) BOOL followed;
@end

@interface LWPodcastCover (ViewTesting)
/// Replace the image view before the first binding so the test cannot open a URL session.
- (void)setArtwork:(LWArtworkView *)artwork;
@property (nonatomic, readonly) UIView *disc;
@property (nonatomic, readonly) UIView *capsule;
@property (nonatomic, readonly) UILabel *word;
@end

/// Inspect the actual reusable cell, including views that can collapse on a layout change.
@interface LWPodcastCell (ViewTesting)
@property (nonatomic, readonly) UILabel *name;
@property (nonatomic, readonly) UILabel *creator;
@property (nonatomic, readonly) UILabel *status;
@property (nonatomic, readonly) UILabel *audience;
@end

/// Give the real artwork loader two local identities without constructing a remote Parse file.
@interface LWArtworkChannel : LWChannel
@end

@implementation LWArtworkChannel
- (NSURL *)coverartURL { return [NSURL URLWithString:[@"https://example.invalid/" stringByAppendingString:self.channelId]]; }
- (NSURL *)coverartThumbnail200URL { return [self.coverartURL URLByAppendingPathComponent:@"small"]; }
@end

/// Hold replies so a canceled request can deliberately complete after a new binding.
@interface LWDeferredArtwork : LWArtworkView
@property (nonatomic, copy) void (^reply)(UIImage *);
@property (nonatomic, strong) NSURL *requested;
/// Count actual attempts, including requests repeated for the very same URL.
@property (nonatomic) NSUInteger attempts;
@end

@implementation LWDeferredArtwork
/**
 Supply local URL identities for the catalog fixtures, which have no Parse files.
 @param channel The current fixture, or `nil` when the collection recycles the cell.
 */
- (void)showArtworkForChannel:(LWChannel *)channel {
    [super showArtworkForChannel:channel ? [LWArtworkChannel channelWithObject:channel.parseObject] : nil];
}

- (LWArtworkRequest *)requestImageAtURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
    self.attempts++;
    self.requested = url;
    self.reply = completion;
    return nil;
}
@end

/// Exercise the real cell and cover with a controlled image response for every dequeued item.
@interface LWArtworkFixtureCell : LWPodcastCell
@end

@implementation LWArtworkFixtureCell
/**
 Install the offline loader in the same position as the original artwork.
 @param frame Cell bounds supplied by the collection layout.
 @returns A reusable cell that records requests without contacting a server.
 */
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    [self.cover.artwork removeFromSuperview];
    [self.cover setArtwork:LWDeferredArtwork.new];
    [self.cover insertSubview:self.cover.artwork atIndex:0];
    return self;
}
@end

@interface LWUserManager (ViewTesting)
- (instancetype)initSingleton;
@end

/// Only the detached preview session allows its current guest to be supplied by the test.
@protocol LWMutablePreviewSession <NSObject>
/// A local Parse user whose subscriptions replace those of the previous preview listener.
@property (nonatomic, strong) PFUser *guest;
@end

/// Exercise the real favorite field and both retry controls without a Parse transport.
@interface LWOfflineListener : PFUser
/// When nonnil, return this error to the save callback.
@property (nonatomic, strong) NSError *failure;
@end

@implementation LWOfflineListener
@synthesize failure;
/**
 Preserve the accepted array as the baseline for the next local edit. Without a real save,
 Parse would try to merge a later `Remove` with the previous `AddUnique` operation.
 @param block Receives the simulated save result before the next action.
 */
- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    if (!self.failure) self[kChannelsKeyPath] = self.channelIds.copy ?: @[];
    block(!self.failure, self.failure);
}

/**
 Keep even a reconciliation after a remove inside the fixture.
 @param block Receives the local user and the same simulated error as a save.
 */
- (void)fetchInBackgroundWithBlock:(PFObjectResultBlock)block {
    if (block) block(self, self.failure);
}
@end

/// Keep recovery pending until the test supplies a failure or a refreshed list.
@interface LWRecoveryUsers : LWUserManager
/// Optional saved guest for tests that toggle a subscription.
@property (nonatomic, strong) LWOfflineListener *guest;
@property (nonatomic, strong) NSError *failure;
@property (nonatomic) BOOL pending;
@property (nonatomic) NSInteger attempts;
@end

@implementation LWRecoveryUsers
- (NSError *)sessionRecoveryError { return self.failure; }
- (BOOL)isRecoveringSession { return self.pending; }
- (PFUser *)currentUser { return self.guest; }
- (void)retrySessionRecovery {
    self.pending = YES;
    self.attempts++;
}
@end

@interface LWCatalogViewTests : XCTestCase
@end

@implementation LWCatalogViewTests

/// The same dimensions and display scale as mockup 01b, with navigation and accessory space omitted.
- (LWCatalogViewController *)catalog:(NSString *)mode {
    LWCatalogViewController *page = [LWCatalogViewController previewForMode:mode];
    page.sortOrder = LWActivityOrderFollowers;
    page.view.frame = CGRectMake(0, 0, 393, 540);
    page.view.traitOverrides.displayScale = 3;
    page.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [page.view layoutIfNeeded];
    return page;
}

/**
 The hostless runner has no UIApplication to dispatch target actions. Invoke the control's registered selector.
 @param control Filter or retry button under test.
 @param page Expected receiver of the zero-argument action.
 @param event The same event a tap would send.
 */
- (void)activate:(UIControl *)control page:(UIViewController *)page event:(UIControlEvents)event {
    NSArray *selectors = [control actionsForTarget:page forControlEvent:event];
    XCTAssertEqual(selectors.count, 1u);
    if (selectors.count != 1) return;
    SEL action = NSSelectorFromString(selectors.firstObject);
    NSInvocation *call = [NSInvocation invocationWithMethodSignature:[page methodSignatureForSelector:action]];
    call.selector = action;
    [call invokeWithTarget:page];
}

/// Navigate through the same filter target used by touch and VoiceOver.
- (void)selectLive:(LWCatalogViewController *)page {
    page.filter.selectedSegmentIndex = 0;
    [self activate:page.filter page:page event:UIControlEventValueChanged];
    [page.view layoutIfNeeded];
}

/**
 Invokes the actual navigation item without an application host.
 @param page Mounted catalog whose layout should change.
 */
- (void)toggle:(LWCatalogViewController *)page {
    UIBarButtonItem *button = page.navigationItem.rightBarButtonItem;
    XCTAssertEqual(button.target, page);
    XCTAssertNotNil(button.image);
    XCTAssertGreaterThan(button.accessibilityLabel.length, 0u);
    if (!button.action) { XCTFail(@"Missing layout action"); return; }
    NSInvocation *call = [NSInvocation invocationWithMethodSignature:[page methodSignatureForSelector:button.action]];
    call.selector = button.action;
    [call invokeWithTarget:page];
    [page.view layoutIfNeeded];
}

/// The two sorted groups flow across a row without leaving a gap after the fifth live item.
- (void)testThreeColumnsAndSharedOrderWithAnOddLiveCount {
    LWCatalogViewController *page = [self catalog:@"grid"];
    XCTAssertEqualObjects([page.rows valueForKey:@"channelId"], (@[@"bravo", @"charlie", @"echo", @"golf", @"alpha", @"foxtrot", @"delta", @"zebra"]));
    XCTAssertTrue([[page.filter titleForSegmentAtIndex:1] containsString:@"(8)"]);
    [self selectLive:page];
    XCTAssertEqual(page.grid.numberOfSections, 1);
    XCTAssertEqual([page.grid numberOfItemsInSection:0], 5);
    XCTAssertEqualWithAccuracy([page.filter alignmentRectForFrame:page.filter.frame].size.height, 41, 0.5);
    /// Covers start below the filter. From iOS 26 on they can also scroll behind it.
    XCTAssertEqualWithAccuracy(page.grid.frame.origin.y + page.grid.adjustedContentInset.top, 41, 0.5);
    if (@available(iOS 26.0, *)) XCTAssertEqual(page.grid.frame.origin.y, 0);
    XCTAssertEqualWithAccuracy(page.filter.frame.size.width, 367, 0.5);
    for (NSInteger i = 0; i < 4; i++) {
        CGRect frame = [page.grid layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]].frame;
        XCTAssertEqualWithAccuracy(frame.origin.x * 3, 36 + (i % 3) * 381, 0.5);
        XCTAssertEqualWithAccuracy(frame.size.width * 3, 345, 0.5);
        XCTAssertEqualWithAccuracy(frame.origin.y * 3, i < 3 ? 78 : 591, 1);
    }
    XCTAssertEqualObjects([page.rows valueForKey:@"channelId"], (@[@"bravo", @"charlie", @"echo", @"golf", @"alpha"]));
    XCTAssertTrue([[page.filter titleForSegmentAtIndex:1] containsString:@"(8)"]);
}

// MARK: - Sections by Activity

/**
 Builds a catalog with podcasts in all four sections.
 @param live Names on air in addition to the first one.
 @returns Three live, twelve recent, twelve earlier and twelve silent podcasts, less those that moved on air.
 */
- (NSArray<PFObject *> *)datedPodcastsWithLive:(NSArray<NSString *> *)live {
    NSArray *ages = @[@0, @1, @90, @800];
    NSMutableArray *podcasts = NSMutableArray.new;
    for (NSUInteger section = 0; section < ages.count; section++) {
        for (NSUInteger item = 0; item < (section ? 12 : 3); item++) {
            NSString *name = [NSString stringWithFormat:@"%c%02lu", "lres"[section], (unsigned long)item];
            BOOL onAir = !section || [live containsObject:name];
            PFObject *object = [self registration:name name:name state:onAir ? @"live" : @"offline" followers:50 - (NSInteger)item];
            object[LWChannelFieldLastActivityAt] = [NSDate dateWithTimeIntervalSinceNow:-86400 * [ages[section] doubleValue] - (NSTimeInterval)item];
            [podcasts addObject:object];
        }
    }
    return podcasts;
}

/// Expects every podcast of the catalog in the grid, except those behind the collapsed heading.
- (LWCatalogViewController *)datedPageWithDefaults:(NSUserDefaults *)defaults {
    LWCatalogViewController *fixture = [self catalog:@"loading"];
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:fixture.users defaults:defaults refresh:^{}];
    page.view.frame = CGRectMake(0, 0, 393, 540);
    page.view.traitOverrides.displayScale = 3;
    page.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [page.catalog takeFetchedObjects:[self datedPodcastsWithLive:@[]] error:nil];
    [page.view layoutIfNeeded];
    return page;
}

- (LWCatalogSectionHeading *)headingOfSection:(NSInteger)section onPage:(LWCatalogViewController *)page {
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:section];
    NSString *kind = UICollectionElementKindSectionHeader;
    LWScroll(page, CGRectGetMinY([page.grid layoutAttributesForSupplementaryElementOfKind:kind atIndexPath:path].frame) - 100);
    [page.grid layoutIfNeeded];
    return (LWCatalogSectionHeading *)[page.grid supplementaryViewForElementKind:kind atIndexPath:path];
}

- (CGFloat)headingHeightOfSection:(NSInteger)section onPage:(LWCatalogViewController *)page {
    id<UICollectionViewDelegateFlowLayout> layout = (id)page.grid.delegate;
    return [layout collectionView:page.grid layout:page.grid.collectionViewLayout referenceSizeForHeaderInSection:section].height;
}

- (NSArray<NSNumber *> *)itemCountsOnPage:(LWCatalogViewController *)page {
    NSMutableArray *counts = NSMutableArray.new;
    for (NSInteger section = 0; section < page.grid.numberOfSections; section++) [counts addObject:@([page.grid numberOfItemsInSection:section])];
    return counts;
}

/// Where a podcast appears below the header.
- (CGFloat)positionOf:(NSString *)identifier onPage:(LWCatalogViewController *)page {
    NSIndexPath *path = [page indexPathOfChannel:[page.catalog podcastWithId:identifier]];
    XCTAssertNotNil(path, @"%@", identifier);
    return path ? CGRectGetMinY([page.grid layoutAttributesForItemAtIndexPath:path].frame) - page.readingOffset : NAN;
}

- (void)testOnlyTheCompleteCatalogHasSectionsInBothLayouts {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    UITabBarController *tabs = page.catalogTabs;
    for (NSUInteger layout = 0; layout < 2; layout++) {
        XCTAssertEqualObjects([self itemCountsOnPage:page], (@[@3, @12, @12, @0]));
        XCTAssertEqual(page.rows.count, 39u);
        XCTAssertTrue([[page.filter titleForSegmentAtIndex:1] containsString:@"(39)"]);
        for (NSInteger section = 0; section < LWActivitySectionCount; section++) XCTAssertGreaterThanOrEqual([self headingHeightOfSection:section onPage:page], 44);
        [self toggle:page];
    }
    [self selectLive:page];
    XCTAssertEqualObjects([self itemCountsOnPage:page], @[@3]);
    XCTAssertEqual([self headingHeightOfSection:0 onPage:page], 0);
    LWCatalogViewController *search = (LWCatalogViewController *)((UINavigationController *)tabs.viewControllers[2]).viewControllers.firstObject;
    search.view.frame = page.view.frame;
    [search.view layoutIfNeeded];
    XCTAssertEqualObjects([self itemCountsOnPage:search], @[@39]);
    XCTAssertEqual([self headingHeightOfSection:0 onPage:search], 0);

    /// Sections without podcasts leave no trace, including at both ends.
    page.filter.selectedSegmentIndex = 1;
    [self activate:page.filter page:page event:UIControlEventValueChanged];
    PFObject *only = [self registration:@"only" name:@"Only" state:@"offline" followers:1];
    only[LWChannelFieldLastActivityAt] = [NSDate dateWithTimeIntervalSinceNow:-86400];
    [page.catalog takeFetchedObjects:@[only] error:nil];
    [page.view layoutIfNeeded];
    XCTAssertEqualObjects([self itemCountsOnPage:page], (@[@0, @1, @0, @0]));
    XCTAssertEqual([self headingHeightOfSection:LWActivitySectionOnAir onPage:page], 0);
    XCTAssertEqual([self headingHeightOfSection:LWActivitySectionSilent onPage:page], 0);
    XCTAssertEqualWithAccuracy([self positionOf:@"only" onPage:page], [self headingHeightOfSection:LWActivitySectionRecent onPage:page] + 12, 0.5);
}

- (void)testTheLastSectionOpensStaysOpenAndSpeaksItsState {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    LWCatalogViewController *page = [self datedPageWithDefaults:defaults];
    XCTAssertNil([self headingOfSection:LWActivitySectionRecent onPage:page].button);
    LWCatalogSectionHeading *heading = [self headingOfSection:LWActivitySectionSilent onPage:page];
    XCTAssertEqualObjects(heading.button.accessibilityValue, @"12");
    XCTAssertGreaterThan(heading.button.accessibilityLabel.length, 0u);
    XCTAssertEqual(heading.button.accessibilityExpandedStatus, UIAccessibilityExpandedStatusCollapsed);
    XCTAssertTrue(heading.button.accessibilityTraits & UIAccessibilityTraitButton);
    XCTAssertTrue(heading.button.accessibilityTraits & UIAccessibilityTraitHeader);

    heading.toggle();
    XCTAssertEqualObjects([self itemCountsOnPage:page], (@[@3, @12, @12, @12]));
    XCTAssertEqual([self headingOfSection:LWActivitySectionSilent onPage:page].button.accessibilityExpandedStatus, UIAccessibilityExpandedStatusExpanded);
    XCTAssertEqual([LWActivitySections collapsedSectionsInDefaults:defaults].count, 0u);
    XCTAssertEqualObjects([self itemCountsOnPage:[self datedPageWithDefaults:defaults]], (@[@3, @12, @12, @12]));

    /// Taps in a row never leave UIKit and the catalog with different counts, whatever moves.
    for (NSNumber *motion in @[@(LWViewMotionMove), @(LWViewMotionMove), @(LWViewMotionFade), @(LWViewMotionMove), @(LWViewMotionNone)]) {
        [page toggleSection:LWActivitySectionSilent withMotion:motion.integerValue];
        [page.catalog takeFetchedObjects:[self datedPodcastsWithLive:@[@"s03"]] error:nil];
        [page.view layoutIfNeeded];
    }
    XCTAssertEqualObjects([self itemCountsOnPage:page], (@[@4, @12, @12, @0]));
    XCTAssertEqualObjects([self headingOfSection:LWActivitySectionSilent onPage:page].button.accessibilityValue, @"11");
    XCTAssertEqualObjects([LWActivitySections collapsedSectionsInDefaults:defaults], [NSIndexSet indexSetWithIndex:LWActivitySectionSilent]);
}

/// Shows start and end behind every combination of collapsed headings, and the other pages stay complete.
- (void)testShowsStartAndEndWhileSectionsAreCollapsed {
    NSArray *steps = @[@[@"e03"], @[@"e03", @"s01", @"r02"], @[@"s01"], @[]];
    for (NSUInteger bits = 0; bits < 8; bits++) {
        LWCatalogViewController *page = [self datedPageWithDefaults:nil];
        if (bits & 1) [page toggleSection:LWActivitySectionOnAir withMotion:LWViewMotionMove];
        if (bits & 2) [page toggleSection:LWActivitySectionEarlier withMotion:LWViewMotionFade];
        if (bits & 4) [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
        NSArray *collapsed = @[@((bits & 1) != 0), @NO, @((bits & 2) != 0), @((bits & 4) == 0)];
        for (NSArray *live in steps) {
            [page.catalog takeFetchedObjects:[self datedPodcastsWithLive:live] error:nil];
            [page.view layoutIfNeeded];
            NSUInteger total = 0;
            for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
                NSUInteger count = page.groups[section].count;
                total += count;
                XCTAssertEqual([page.grid numberOfItemsInSection:section], [collapsed[section] boolValue] ? 0 : (NSInteger)count, @"%lu, section %ld", (unsigned long)bits, (long)section);
                XCTAssertGreaterThanOrEqual([self headingHeightOfSection:section onPage:page], 44);
            }
            XCTAssertEqual(total, 39u);
            XCTAssertEqual(page.groups[LWActivitySectionOnAir].count, 3 + live.count);
            NSString *spoken = [NSString stringWithFormat:@"%lu", (unsigned long)(3 + live.count)];
            XCTAssertEqualObjects([self headingOfSection:LWActivitySectionOnAir onPage:page].button.accessibilityValue, spoken);
        }
        [self selectLive:page];
        XCTAssertEqualObjects([self itemCountsOnPage:page], @[@3]);
    }
}

/// The tapped heading stays under the finger, in both directions and with a collapsed section above it.
- (void)testATappedHeadingKeepsItsPlace {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    for (NSNumber *section in @[@(LWActivitySectionEarlier), @(LWActivitySectionEarlier), @(LWActivitySectionOnAir), @(LWActivitySectionEarlier)]) {
        NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:section.integerValue];
        [self headingOfSection:section.integerValue onPage:page];
        /// The first heading cannot rest below the top of the page.
        if (page.grid.contentOffset.y < -page.grid.adjustedContentInset.top) page.grid.contentOffset = CGPointMake(0, -page.grid.adjustedContentInset.top);
        CGFloat (^place)(void) = ^{
            return CGRectGetMinY([page.grid layoutAttributesForSupplementaryElementOfKind:UICollectionElementKindSectionHeader atIndexPath:path].frame) - page.grid.contentOffset.y;
        };
        CGFloat before = place();
        [page toggleSection:section.integerValue withMotion:LWViewMotionNone];
        [page.view layoutIfNeeded];
        XCTAssertEqualWithAccuracy(place(), before, 0.5, @"%@", section);
    }
}

/// Collapsing above the viewport is only possible with VoiceOver or a keyboard, and the podcasts being read stay.
- (void)testCollapsingAboveTheViewportKeepsTheReadingPosition {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    LWScroll(page, page.readingOffset + [self positionOf:@"s03" onPage:page] + 9);
    [page.view layoutIfNeeded];
    [page.grid.delegate scrollViewWillBeginDragging:page.grid];
    for (NSUInteger turn = 0; turn < 2; turn++) {
        [page toggleSection:LWActivitySectionEarlier withMotion:LWViewMotionNone];
        [page.view layoutIfNeeded];
        XCTAssertEqualWithAccuracy([self positionOf:@"s03" onPage:page], -9, 0.5);
    }
}

/// VoiceOver hears the title, the period and the count.
- (void)testHeadingsSpeakTheirPeriod {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    LWCatalogSectionHeading *recent = [self headingOfSection:LWActivitySectionRecent onPage:page];
    UILabel *label = recent.subviews.firstObject;
    XCTAssertTrue(label.isAccessibilityElement);
    XCTAssertTrue([label.accessibilityLabel containsString:NSLocalizedString(@"last 30 days", nil)]);
    XCTAssertTrue([label.text containsString:NSLocalizedString(@"last 30 days", nil)]);
    XCTAssertEqualObjects(label.accessibilityValue, @"12");
    LWCatalogSectionHeading *earlier = [self headingOfSection:LWActivitySectionEarlier onPage:page];
    XCTAssertTrue([earlier.button.accessibilityLabel containsString:NSLocalizedString(@"30 days to 1 year", nil)]);
    XCTAssertEqualObjects(earlier.button.accessibilityValue, @"12");
    XCTAssertFalse([[self headingOfSection:LWActivitySectionSilent onPage:page].button.accessibilityLabel containsString:@","]);
}

/// Six more shows start above the viewport, and even the anchor itself may leave.
- (void)testTheReadingPositionSurvivesMovesBetweenSections {
    for (NSUInteger layout = 0; layout < 2; layout++) {
        /// A show that ended counts as recent from then on, so each layout needs a catalog of its own.
        LWCatalogViewController *page = [self datedPageWithDefaults:nil];
        [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
        if (layout) [self toggle:page];
        LWScroll(page, page.readingOffset + [self positionOf:@"e03" onPage:page] + 9);
        [page.view layoutIfNeeded];
        [page.grid.delegate scrollViewWillBeginDragging:page.grid];
        [page.catalog takeFetchedObjects:[self datedPodcastsWithLive:@[@"r00", @"r01", @"r02", @"s00", @"s01", @"s02"]] error:nil];
        [page.view layoutIfNeeded];
        XCTAssertEqualWithAccuracy([self positionOf:@"e03" onPage:page], -9, 0.5);

        CGFloat neighbor = [self positionOf:@"e04" onPage:page];
        [page.catalog takeFetchedObjects:[self datedPodcastsWithLive:@[@"e03"]] error:nil];
        [page.view layoutIfNeeded];
        XCTAssertEqual([page indexPathOfChannel:[page.catalog podcastWithId:@"e03"]].section, LWActivitySectionOnAir);
        XCTAssertEqualWithAccuracy([self positionOf:@"e04" onPage:page], neighbor, 0.5);

        [page switchLayoutWithMotion:LWViewMotionMove];
        NSIndexPath *kept = [page indexPathOfChannel:[page.catalog podcastWithId:@"e04"]];
        XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:kept]);
    }
}

/**
 Builds the dated catalog so that every order sorts it differently.
 @param live Names on air in addition to the first three.
 @param shift Moves activity and followers on by this many places, as a server update would.
 */
- (NSArray<PFObject *> *)sortablePodcastsWithLive:(NSArray<NSString *> *)live shift:(NSInteger)shift {
    NSArray<PFObject *> *podcasts = [self datedPodcastsWithLive:live];
    NSArray<NSNumber *> *ages = @[@0, @1, @90, @800];
    for (NSUInteger index = 0; index < podcasts.count; index++) {
        NSInteger section = index < 3 ? 0 : (NSInteger)(index - 3) / 12 + 1, count = section ? 12 : 3, item = section ? (NSInteger)(index - 3) % 12 : (NSInteger)index;
        podcasts[index][LWChannelFieldFollowerCount] = @((item * 5 + shift) % count);
        podcasts[index][LWChannelFieldLastActivityAt] = [NSDate dateWithTimeIntervalSinceNow:-86400 * ages[section].doubleValue - 60.0 * ((count - item + shift) % count)];
    }
    return podcasts;
}

/// Compares the groups, the flat rows and the counts UIKit holds with the shared order.
- (void)expectPage:(LWCatalogViewController *)page sortedBy:(LWActivityOrder)order {
    [page.view layoutIfNeeded];
    NSDictionary *sections = [LWActivitySections sectionsForCatalog:[page.catalog channelsMatchingSearchTerm:nil favoriteIDs:nil] now:NSDate.date order:order];
    BOOL flat = page.filter.selectedSegmentIndex == 0;
    XCTAssertEqual(page.groups.count, flat ? 1u : 4u);
    for (NSUInteger section = 0; section < page.groups.count; section++) {
        XCTAssertEqualObjects([page.groups[section] valueForKey:@"channelId"], [sections[@(section)] valueForKey:@"channelId"]);
        XCTAssertEqual([page.grid numberOfItemsInSection:section], (NSInteger)page.groups[section].count);
    }
}

- (UIBarButtonItem *)sortButtonOf:(LWCatalogViewController *)page {
    return page.navigationItem.rightBarButtonItems.count > 1 ? page.navigationItem.rightBarButtonItems[1] : nil;
}

/// The menu sorts both segments, starts at the top, and the next launch and the next language keep the choice.
- (void)testTheMenuSortsBothSegmentsAndIsRemembered {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    LWCatalogViewController *page = [self datedPageWithDefaults:defaults];
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    [page.catalog takeFetchedObjects:[self sortablePodcastsWithLive:@[] shift:0] error:nil];
    [self expectPage:page sortedBy:LWActivityOrderLatest];
    XCTAssertGreaterThan([self sortButtonOf:page].accessibilityLabel.length, 0u);

    for (NSNumber *order in @[@(LWActivityOrderName), @(LWActivityOrderFollowers), @(LWActivityOrderLatest), @(LWActivityOrderFollowers)]) {
        LWScroll(page, 900);
        [page.grid.delegate scrollViewWillBeginDragging:page.grid];
        UIMenu *menu = [self sortButtonOf:page].menu;
        XCTAssertTrue(menu.options & UIMenuOptionsSingleSelection);
        XCTAssertEqual(menu.children.count, 3u);
        [(UIAction *)menu.children[order.unsignedIntegerValue] performWithSender:nil target:nil];
        [self expectPage:page sortedBy:order.integerValue];
        XCTAssertEqualWithAccuracy(page.grid.contentOffset.y, -page.grid.adjustedContentInset.top, 0.5);
        XCTAssertEqual([LWActivitySections orderInDefaults:defaults], order.integerValue);
        for (UIAction *action in [self sortButtonOf:page].menu.children) {
            BOOL chosen = action == [self sortButtonOf:page].menu.children[order.unsignedIntegerValue];
            XCTAssertEqual(action.state, chosen ? UIMenuElementStateOn : UIMenuElementStateOff);
            if (chosen) XCTAssertEqualObjects([self sortButtonOf:page].accessibilityValue, action.title);
        }
        [self selectLive:page];
        [self expectPage:page sortedBy:order.integerValue];
        page.filter.selectedSegmentIndex = 1;
        [self activate:page.filter page:page event:UIControlEventValueChanged];
    }

    /// The current choice again leaves the reading position alone.
    LWScroll(page, 900);
    CGFloat offset = page.grid.contentOffset.y;
    [(UIAction *)[self sortButtonOf:page].menu.children[LWActivityOrderFollowers] performWithSender:nil target:nil];
    XCTAssertEqual(page.grid.contentOffset.y, offset);

    XCTAssertEqualObjects([self sortButtonOf:[self datedPageWithDefaults:defaults]].accessibilityValue, [self sortButtonOf:page].accessibilityValue);
    LWCatalogViewController *next = [[LWCatalogViewController alloc] initWithCatalog:page.catalog userManager:page.users defaults:nil refresh:^{}];
    next.view.frame = page.view.frame;
    [next adoptStateOfPage:page];
    [self expectPage:next sortedBy:LWActivityOrderFollowers];
    XCTAssertEqual(((UIAction *)[self sortButtonOf:next].menu.children[LWActivityOrderFollowers]).state, UIMenuElementStateOn);
}

/// Shows start and end, and the server changes activity and followers, whichever order is chosen.
- (void)testServerUpdatesAreSafeUnderEveryOrder {
    for (NSInteger order = 0; order < LWActivityOrderCount; order++) {
        LWCatalogViewController *page = [self datedPageWithDefaults:nil];
        [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
        [(UIAction *)[self sortButtonOf:page].menu.children[order] performWithSender:nil target:nil];
        NSArray *steps = @[@[@[], @0], @[@[], @5], @[@[@"e03"], @5], @[@[@"e03", @"s01", @"r02"], @2], @[@[@"s01"], @2], @[@[], @7]];
        for (NSArray *step in steps) {
            [page.catalog takeFetchedObjects:[self sortablePodcastsWithLive:step[0] shift:[step[1] integerValue]] error:nil];
            [self expectPage:page sortedBy:order];
        }
    }
}

/// Favorites and Search keep the published order and offer no other.
- (void)testOnlyThePodcastsTabCanBeSorted {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    [LWActivitySections storeOrder:LWActivityOrderName inDefaults:defaults];
    LWCatalogViewController *page = [self datedPageWithDefaults:defaults];
    [page.catalog takeFetchedObjects:[self sortablePodcastsWithLive:@[] shift:0] error:nil];
    UITabBarController *tabs = page.catalogTabs;
    for (NSUInteger tab = 1; tab < 3; tab++) {
        LWCatalogViewController *other = (LWCatalogViewController *)((UINavigationController *)tabs.viewControllers[tab]).viewControllers.firstObject;
        other.view.frame = page.view.frame;
        [other.view layoutIfNeeded];
        for (UIBarButtonItem *item in other.navigationItem.rightBarButtonItems) XCTAssertNil(item.menu);
        if (tab == 1) continue;
        NSDictionary *catalog = [page.catalog channelsMatchingSearchTerm:nil favoriteIDs:nil];
        NSArray *published = [[catalog[@(LWChannelSectionLive)] arrayByAddingObjectsFromArray:catalog[@(LWChannelSectionOffline)]] valueForKey:@"channelId"];
        XCTAssertEqualObjects([other.rows valueForKey:@"channelId"], published);
    }
}

/// A new language replaces the page. Without stored defaults it still opens the same section.
- (void)testTheNextLanguageKeepsTheOpenSection {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    LWCatalogViewController *next = [[LWCatalogViewController alloc] initWithCatalog:page.catalog userManager:page.users defaults:nil refresh:^{}];
    next.view.frame = page.view.frame;
    [next adoptStateOfPage:page];
    [next.view layoutIfNeeded];
    XCTAssertEqualObjects([self itemCountsOnPage:next], (@[@3, @12, @12, @12]));

    NSArray *titles = @[@"On Air Now", @"Recently on Air", @"A While Ago", @"Silent for over a Year", @"Last activity", @"last 30 days", @"30 days to 1 year",
                        @"Sort By", @"Latest Activity", @"Alphabetical", @"Followers"];
    for (NSString *language in @[@"de", @"es", @"fr", @"tr"]) {
        NSBundle *strings = [NSBundle bundleWithPath:[[NSBundle bundleForClass:LWCatalogViewController.class] pathForResource:language ofType:@"lproj"]];
        XCTAssertNotNil(strings, @"%@", language);
        for (NSString *title in titles) XCTAssertNotEqualObjects([strings localizedStringForKey:title value:title table:nil], title, @"%@", language);
    }
}

/// The last row of the link card, alone without links and absent on air.
- (void)testDetailsCloseTheLinksWithTheLastActivity {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    LWPodcastDetailsViewController *details = LWPodcastDetailsViewController.new;
    details.view.frame = CGRectMake(0, 0, 393, 852);
    void (^show)(NSString *, NSInteger, NSString *) = ^(NSString *state, NSInteger days, NSString *website) {
        PFObject *object = [self registration:@"p" name:@"P" state:state followers:1];
        if (days >= 0) object[LWChannelFieldLastActivityAt] = [NSDate dateWithTimeIntervalSinceNow:-86400.0 * days];
        if (website) object[LWChannelFieldWebsiteUrl] = website;
        [details showChannel:[[LWChannel alloc] initWithObject:object] favorite:NO listen:nil favorites:nil];
        [details.view layoutIfNeeded];
    };
    show(@"offline", 400, @"https://example.com");
    UIView *row = details.lastActivity;
    XCTAssertTrue(row.isAccessibilityElement);
    XCTAssertEqual(row.accessibilityTraits, UIAccessibilityTraitStaticText);
    XCTAssertFalse(row.userInteractionEnabled);
    XCTAssertFalse(details.activitySeparator.hidden);
    UIButton *link = (UIButton *)details.links.arrangedSubviews.firstObject;
    UIButton *content = (UIButton *)row.subviews.firstObject;
    UILabel *day = (UILabel *)row.subviews.lastObject;
    XCTAssertEqualObjects(day.text, row.accessibilityValue);
    XCTAssertFalse(day.hidden);
    XCTAssertEqualWithAccuracy(CGRectGetHeight(row.frame), CGRectGetHeight(link.frame), 0.5);
    XCTAssertEqualWithAccuracy(CGRectGetMidX(content.imageView.frame), CGRectGetMidX(link.imageView.frame), 3);
    XCTAssertEqualObjects(content.titleLabel.font, link.titleLabel.font);
    XCTAssertEqual(day.font.pointSize, link.titleLabel.font.pointSize);
    XCTAssertGreaterThan(CGRectGetMinX(day.frame), CGRectGetMaxX(content.titleLabel.frame));

    /// One line is too narrow for the largest text.
    details.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    [details.view updateTraitsIfNeeded];
    [details.view layoutIfNeeded];
    XCTAssertTrue(day.hidden);
    XCTAssertEqualObjects(content.configuration.subtitle, row.accessibilityValue);
    XCTAssertGreaterThanOrEqual(CGRectGetMinY(content.subtitleLabel.frame), CGRectGetMaxY(content.titleLabel.frame) - 1);
    XCTAssertLessThanOrEqual(CGRectGetMaxY(content.subtitleLabel.frame), CGRectGetHeight(row.frame));
    XCTAssertGreaterThanOrEqual(CGRectGetHeight(content.titleLabel.frame) + 1, [content.titleLabel sizeThatFits:CGSizeMake(CGRectGetWidth(content.titleLabel.frame), CGFLOAT_MAX)].height);
    details.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [details.view updateTraitsIfNeeded];
    [details.view layoutIfNeeded];
    XCTAssertFalse(day.hidden);

    show(@"offline", 400, nil);
    XCTAssertFalse(details.linkPanel.hidden);
    XCTAssertTrue(details.activitySeparator.hidden);
    XCTAssertEqualWithAccuracy(CGRectGetHeight(details.linkPanel.frame), CGRectGetHeight(row.frame), 0.5);
    show(@"live", 400, @"https://example.com");
    XCTAssertTrue(row.hidden);
    XCTAssertTrue(details.activitySeparator.hidden);
    XCTAssertFalse(details.linkPanel.hidden);
    show(@"offline", -1, nil);
    XCTAssertTrue(details.linkPanel.hidden);
}

- (void)testHeadingsGrowWithTheTextSize {
    LWCatalogViewController *page = [self datedPageWithDefaults:nil];
    CGFloat normal = [self headingHeightOfSection:LWActivitySectionSilent onPage:page];
    page.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    [page.view updateTraitsIfNeeded];
    [page.view layoutIfNeeded];
    CGFloat large = [self headingHeightOfSection:LWActivitySectionSilent onPage:page];
    XCTAssertGreaterThan(large, 2 * normal);
    LWCatalogSectionHeading *heading = [[LWCatalogSectionHeading alloc] initWithFrame:CGRectMake(0, 0, 393, large)];
    heading.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryAccessibilityExtraExtraExtraLarge;
    [heading updateTraitsIfNeeded];
    UILabel *label = heading.subviews.firstObject;
    for (NSNumber *width in @[@320, @393]) {
        for (NSString *period in @[@"", @"30 Tage bis 1 Jahr"]) {
            NSString *shown = period.length ? period : nil;
            CGFloat height = [LWCatalogSectionHeading heightForTitle:@"Seit über einem Jahr still" period:shown count:123 collapsible:YES width:width.doubleValue traits:heading.traitCollection];
            heading.frame = CGRectMake(0, 0, width.doubleValue, height);
            [heading showTitle:@"Seit über einem Jahr still" period:shown count:123 expanded:NO];
            [heading layoutIfNeeded];
            XCTAssertLessThanOrEqual([label sizeThatFits:CGSizeMake(CGRectGetWidth(label.frame), CGFLOAT_MAX)].height, height);
            XCTAssertLessThan(CGRectGetMaxX(label.frame), CGRectGetMinX(heading.subviews[1].frame));
        }
    }
}

/// Recreate the controller with the same isolated preferences to simulate relaunch in both modes.
- (void)testLayoutChoicePersistsAndSwitchingPreservesTheLiveAnchorWithoutReloading {
    NSString *suite = [@"LWCatalogViewTests." stringByAppendingString:NSUUID.UUID.UUIDString];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    LWCatalogViewController *fixture = [self catalog:@"grid"];
    __block NSUInteger refreshes = 0;
    LWCatalogViewController *(^makePage)(void) = ^{
        LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:fixture.users
                                                                             defaults:[[NSUserDefaults alloc] initWithSuiteName:suite]
                                                                              refresh:^{ refreshes++; }];
        page.view.frame = CGRectMake(0, 0, 414, 180);
        page.view.traitOverrides.displayScale = 2;
        page.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
        [page.view layoutIfNeeded];
        return page;
    };
    LWCatalogViewController *page = makePage();
    [self selectLive:page];
    NSArray *rows = page.rows;
    UICollectionView *collection = page.grid;
    NSIndexPath *anchor = [NSIndexPath indexPathForItem:3 inSection:0];
    CGRect frame = [collection layoutAttributesForItemAtIndexPath:anchor].frame;
    XCTAssertEqualWithAccuracy(frame.size.width, 122, 0.1);
    LWScroll(page, frame.origin.y + 16);
    [collection layoutIfNeeded];
    XCTAssertTrue([collection.indexPathsForVisibleItems containsObject:anchor]);
    NSString *showList = page.navigationItem.rightBarButtonItem.accessibilityLabel;
    [self toggle:page];
    XCTAssertEqual(page.grid, collection);
    XCTAssertEqual(page.rows, rows);
    XCTAssertEqual(page.filter.selectedSegmentIndex, 0);
    XCTAssertTrue([collection.indexPathsForVisibleItems containsObject:anchor]);
    XCTAssertEqualWithAccuracy([collection layoutAttributesForItemAtIndexPath:anchor].frame.size.width, 390, 0.1);
    NSString *showGrid = page.navigationItem.rightBarButtonItem.accessibilityLabel;
    XCTAssertNotEqualObjects(showGrid, showList);
    LWCatalogViewController *reopened = makePage();
    XCTAssertEqualObjects(reopened.navigationItem.rightBarButtonItem.accessibilityLabel, showGrid);
    XCTAssertEqualWithAccuracy([reopened.grid layoutAttributesForItemAtIndexPath:anchor].frame.size.width, 390, 0.1);
    [self toggle:page];
    XCTAssertEqual(page.filter.selectedSegmentIndex, 0);
    XCTAssertTrue([collection.indexPathsForVisibleItems containsObject:anchor]);
    XCTAssertEqualObjects(makePage().navigationItem.rightBarButtonItem.accessibilityLabel, showList);
    XCTAssertEqual(refreshes, 0u);
}

/**
 Inspect the animation immediately without relying on a display link or a fixed delay.
 @param view Surface whose model is already at its destination.
 @param property Layer key path expected to animate.
 @returns The matching basic animation or `nil` when that property is stationary.
 */
- (CABasicAnimation *)animationOn:(UIView *)view property:(NSString *)property {
    for (NSString *key in view.layer.animationKeys) {
        /// Ignore UIKit transitions unrelated to the requested geometry or opacity.
        CABasicAnimation *animation = (CABasicAnimation *)[view.layer animationForKey:key];
        if ([animation isKindOfClass:CABasicAnimation.class] && [animation.keyPath isEqual:property]) return animation;
    }
    return nil;
}

/// The second column moves both horizontally and vertically. A publication during travel must stay current.
- (void)testMovingCoverStartsAtItsGridFrameAndReversesWithTheLatestCount {
    LWCatalogViewController *page = [self catalog:@"grid"];
    [self selectLive:page];
    NSIndexPath *path = [NSIndexPath indexPathForItem:1 inSection:0];
    LWPodcastCell *tile = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:path];
    CGRect start = [tile.cover convertRect:tile.cover.bounds toView:page.view];
    [page switchLayoutWithMotion:LWViewMotionMove];
    LWPodcastCell *row = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:path];
    CGRect end = [row.cover convertRect:row.cover.bounds toView:page.view];
    CABasicAnimation *move = [self animationOn:row.cover property:@"transform"];
    XCTAssertNotNil(move);
    XCTAssertNotNil([self animationOn:row.name.superview property:@"opacity"]);
    CATransform3D transform = [move.fromValue CATransform3DValue];
    XCTAssertEqualWithAccuracy(CGRectGetMidX(end) + transform.m41, CGRectGetMidX(start), 0.1);
    XCTAssertEqualWithAccuracy(CGRectGetMidY(end) + transform.m42, CGRectGetMidY(start), 0.1);
    XCTAssertEqualWithAccuracy(CGRectGetWidth(end) * transform.m11, CGRectGetWidth(start), 0.1);
    XCTAssertTrue(CATransform3DIsIdentity(row.cover.layer.transform));
    LWChannel *channel = page.rows[path.item];
    channel.listenerCount++;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil
                                                    userInfo:@{kUserInfoChannelIdKey:channel.channelId}];
    XCTAssertEqualObjects(row.audience.text, channel.audienceText);
    XCTAssertNotNil([self animationOn:row.cover property:@"transform"]);
    [page switchLayoutWithMotion:LWViewMotionMove];
    tile = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:path];
    XCTAssertEqualObjects(tile.accessibilityIdentifier, channel.channelId);
    XCTAssertEqualObjects(tile.audience.text, channel.audienceText);
    XCTAssertTrue(CGRectEqualToRect([tile.cover convertRect:tile.cover.bounds toView:page.view], start));
    XCTAssertEqual(page.filter.selectedSegmentIndex, 0);
    [page switchLayoutWithMotion:LWViewMotionFade];
    CATransition *fade = (CATransition *)[page.view.layer animationForKey:kCATransition];
    XCTAssertEqualObjects(fade.type, kCATransitionFade);
    for (LWPodcastCell *cell in page.grid.visibleCells) {
        XCTAssertNil([self animationOn:cell.cover property:@"transform"]);
        XCTAssertNil([self animationOn:cell.name.superview property:@"opacity"]);
        XCTAssertTrue(CATransform3DIsIdentity(cell.cover.layer.transform));
    }
}

/// Reversing halfway through a switch must hide both covers wherever their paths overlap.
- (void)testSnapshotExcludesOverlappingCoversDuringReversal {
    /// Both layouts use the same reference width and start at the top.
    LWCatalogViewController *page = [self catalog:@"grid"];
    LWCatalogViewController *list = [self catalog:@"grid"];
    [self toggle:list];
    /// Interpolate the actual second and third covers without waiting for a frame.
    NSMutableDictionary<NSString *, NSValue *> *origins = NSMutableDictionary.new;
    for (NSNumber *item in @[@1, @2]) {
        NSIndexPath *path = [NSIndexPath indexPathForItem:item.integerValue inSection:0];
        LWPodcastCell *tile = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:path];
        LWPodcastCell *row = (LWPodcastCell *)[list.grid cellForItemAtIndexPath:path];
        CGRect start = [tile.cover convertRect:tile.cover.bounds toView:page.view];
        CGRect end = [row.cover convertRect:row.cover.bounds toView:list.view];
        CGFloat edge = (start.size.width + end.size.width) / 2;
        CGRect halfway = CGRectMake((start.origin.x + end.origin.x) / 2, (start.origin.y + end.origin.y) / 2, edge, edge);
        origins[page.rows[path.item].channelId] = [NSValue valueWithCGRect:halfway];
    }
    /// The controller installs the same mask on the outgoing view as on a UIKit snapshot.
    UIView *snapshot = [[UIView alloc] initWithFrame:page.grid.frame];
    [page animateCoversFrom:origins outgoing:snapshot];
    CAShapeLayer *mask = (CAShapeLayer *)snapshot.layer.mask;
    XCTAssertNotEqual(mask.path, NULL);
    BOOL evenOdd = [mask.fillRule isEqual:kCAFillRuleEvenOdd];
    /// Sample each cover alone, their intersection and the empty corner between them.
    CGRect second = CGRectOffset(origins[page.rows[1].channelId].CGRectValue, -CGRectGetMinX(page.grid.frame), -CGRectGetMinY(page.grid.frame));
    CGRect third = CGRectOffset(origins[page.rows[2].channelId].CGRectValue, -CGRectGetMinX(page.grid.frame), -CGRectGetMinY(page.grid.frame));
    CGRect overlap = CGRectIntersection(second, third);
    XCTAssertFalse(CGRectIsEmpty(overlap));
    XCTAssertFalse(CGPathContainsPoint(mask.path, NULL, CGPointMake(CGRectGetMidX(second), CGRectGetMidY(second)), evenOdd));
    XCTAssertFalse(CGPathContainsPoint(mask.path, NULL, CGPointMake(CGRectGetMidX(third), CGRectGetMidY(third)), evenOdd));
    XCTAssertFalse(CGPathContainsPoint(mask.path, NULL, CGPointMake(CGRectGetMidX(overlap), CGRectGetMidY(overlap)), evenOdd),
                   @"Snapshot shows both covers at %@", NSStringFromCGRect(overlap));
    XCTAssertTrue(CGPathContainsPoint(mask.path, NULL, CGPointMake(CGRectGetMidX(second), CGRectGetMidY(third)), evenOdd));
}

/// A short list can show only one full podcast. The first column is a different podcast after switching.
- (void)testQuickRoundTripKeepsTheMiddleColumnAnchorAndCancelsTravelOnFilterChange {
    LWCatalogViewController *page = [self catalog:@"grid"];
    page.view.frame = CGRectMake(0, 0, 414, 180);
    [self toggle:page];
    NSIndexPath *anchor = [NSIndexPath indexPathForItem:1 inSection:0];
    CGFloat top = CGRectGetMinY([page.grid layoutAttributesForItemAtIndexPath:anchor].frame);
    LWScroll(page, top);
    [page.grid layoutIfNeeded];
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:anchor]);
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertEqualWithAccuracy(page.readingOffset, top, 0.1);
    LWPodcastCell *row = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:anchor];
    XCTAssertNotNil([self animationOn:row.cover property:@"transform"]);
    [self selectLive:page];
    XCTAssertNil([self animationOn:row.cover property:@"transform"]);
    XCTAssertEqual(page.readingOffset, 0);
    XCTAssertEqual(page.rows.count, 5u);
}

/// A follower change can move the list anchor into a different grid row during the switch.
- (void)testReorderingDuringTravelKeepsTheAnchoredPodcastAcrossLayouts {
    LWCatalogViewController *page = [self catalog:@"grid"];
    page.view.frame = CGRectMake(0, 0, 414, 180);
    [self toggle:page];
    /// Alpha starts in the middle column of the second grid row.
    NSIndexPath *anchor = [NSIndexPath indexPathForItem:4 inSection:0];
    LWChannel *podcast = page.rows[anchor.item];
    LWScroll(page, CGRectGetMinY([page.grid layoutAttributesForItemAtIndexPath:anchor].frame));
    [page.grid layoutIfNeeded];
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:anchor]);
    /// Publish detached fixtures that promote this podcast above its former neighbors.
    NSArray<LWChannel *> *fresh = [self catalog:@"grid"].rows;
    fresh[anchor.item].followerCount = fresh.firstObject.followerCount + 1;
    [page.catalog takeFetchedObjects:[fresh valueForKey:@"parseObject"] error:nil];
    [page.view layoutIfNeeded];
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    XCTAssertEqual(page.rows.firstObject, podcast);
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:first]);
    [page switchLayoutWithMotion:LWViewMotionFade];
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:first]);
    XCTAssertEqualObjects([page.grid cellForItemAtIndexPath:first].accessibilityIdentifier, podcast.channelId);
}

/**
 Publish a local reorder through the manager while the live filter is selected.
 @param podcast Live fixture to move below the least followed show.
 @param page Catalog receiving the new order.
 */
- (void)moveToEndOfLiveList:(LWChannel *)podcast onPage:(LWCatalogViewController *)page {
    /// Only detached objects change before publication.
    NSArray<LWChannel *> *fresh = [self catalog:@"grid"].rows;
    fresh[[fresh indexOfObject:podcast]].followerCount = page.rows.lastObject.followerCount - 1;
    [page.catalog takeFetchedObjects:[fresh valueForKey:@"parseObject"] error:nil];
    [page.view layoutIfNeeded];
    XCTAssertEqual(page.rows.lastObject, podcast);
}

/// A grid that fits cannot express the list's reading position through its scroll offset.
- (void)testReorderingInAFittingGridKeepsTheListAnchorAtZeroOffset {
    /// The live grid fits in this viewport while the fifth list row starts below it.
    LWCatalogViewController *page = [self catalog:@"grid"];
    page.view.frame = CGRectMake(0, 0, 375, 400);
    [self toggle:page];
    [self selectLive:page];
    /// Charlie starts at the top of the list and shares the first grid row with Bravo.
    NSIndexPath *second = [NSIndexPath indexPathForItem:1 inSection:0];
    LWChannel *podcast = page.rows[second.item];
    XCTAssertEqualObjects(podcast.channelId, @"charlie");
    LWScroll(page, CGRectGetMinY([page.grid layoutAttributesForItemAtIndexPath:second].frame));
    [page.grid layoutIfNeeded];
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertLessThanOrEqual(page.grid.contentSize.height, CGRectGetHeight(UIEdgeInsetsInsetRect(page.grid.bounds, page.grid.adjustedContentInset)));
    XCTAssertEqual(page.readingOffset, 0);
    [self moveToEndOfLiveList:podcast onPage:page];
    XCTAssertEqual(page.readingOffset, 0);
    [self toggle:page];
    /// A prepared cell may exist offscreen, so check visibility as well as identity.
    NSIndexPath *last = [NSIndexPath indexPathForItem:page.rows.count - 1 inSection:0];
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:last], @"Row %@ outside %@",
                  NSStringFromCGRect([page.grid layoutAttributesForItemAtIndexPath:last].frame), NSStringFromCGRect(page.grid.bounds));
    XCTAssertEqualObjects([page.grid cellForItemAtIndexPath:last].accessibilityIdentifier, podcast.channelId);
}

/// A fresh filter has no layout anchor, so a newly leading show must stay at the top.
- (void)testReorderingAtTheTopWithoutAnAnchorShowsTheNewLeader {
    LWCatalogViewController *page = [self catalog:@"grid"];
    [self toggle:page];
    [self selectLive:page];
    [self moveToEndOfLiveList:page.rows.firstObject onPage:page];
    XCTAssertEqual(page.readingOffset, 0);
    XCTAssertEqualObjects([page.grid cellForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]].accessibilityIdentifier,
                          page.rows.firstObject.channelId);
}

/// Arrivals have no previous position. Neither reuse nor an offscreen bind can replay their fade.
- (void)testReuseClearsArrivalAndDetachedUpdatesStayImmediate {
    LWCatalogViewController *page = [self catalog:@"grid"];
    XCTAssertEqual(LWMotionForView(page.grid), LWViewMotionNone);
    LWPodcastCell *cell = [[LWPodcastCell alloc] initWithFrame:CGRectMake(0, 0, 115, 159)];
    [page.grid.delegate collectionView:page.grid willDisplayCell:cell forItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    [cell animateFromCoverFrame:CGRectZero];
    XCTAssertNotNil([self animationOn:cell.cover property:@"opacity"]);
    XCTAssertNil([self animationOn:cell.cover property:@"transform"]);
    [cell prepareForReuse];
    [page.grid.delegate collectionView:page.grid willDisplayCell:cell forItemAtIndexPath:[NSIndexPath indexPathForItem:1 inSection:0]];
    XCTAssertNil([self animationOn:cell.cover property:@"opacity"]);
    XCTAssertNil([self animationOn:cell.name.superview property:@"opacity"]);
    XCTAssertNil([cell.audience.layer animationForKey:kCATransition]);
    XCTAssertEqualObjects(cell.accessibilityIdentifier, page.rows[1].channelId);
}

/// The prepared cell is deliberately detached so visible-only updates cannot reach it.
- (void)testPreparedCellRebindsOnDisplayAfterALiveChange {
    LWCatalogViewController *page = [self catalog:@"grid"];
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:0];
    LWPodcastCell *cell = [[LWPodcastCell alloc] initWithFrame:CGRectMake(0, 0, 115, 159)];
    [page.grid.delegate collectionView:page.grid willDisplayCell:cell forItemAtIndexPath:path];
    XCTAssertEqualObjects(cell.audience.text, page.rows.firstObject.audienceText);
    page.rows.firstObject.listenerCount = 42;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil userInfo:@{kUserInfoChannelIdKey:@"bravo"}];
    XCTAssertFalse([cell.audience.text containsString:@"42"]);
    [self toggle:page];
    [page.grid.delegate collectionView:page.grid willDisplayCell:cell forItemAtIndexPath:path];
    XCTAssertTrue([cell.audience.text containsString:@"42"]);
    XCTAssertTrue([cell.accessibilityValue containsString:@"42"]);
    XCTAssertFalse(cell.creator.hidden);
    XCTAssertEqualObjects(cell.creator.text, @"Bravo Studio");
    XCTAssertFalse(cell.cover.disc.hidden);
}

/// List rows share playback and favorites with the grid and fit larger text beside the art.
- (void)testListMetadataDynamicTypeAndSelection {
    LWCatalogViewController *page = [self catalog:@"grid"];
    [self toggle:page];
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    for (UIContentSizeCategory category in @[UIContentSizeCategoryLarge, UIContentSizeCategoryAccessibilityExtraExtraExtraLarge]) {
        page.view.traitOverrides.preferredContentSizeCategory = category;
        [page.view updateTraitsIfNeeded];
        [page.view layoutIfNeeded];
        LWPodcastCell *cell = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:first];
        [cell layoutIfNeeded];
        XCTAssertEqualObjects(cell.name.text, @"Bravo");
        XCTAssertEqualObjects(cell.creator.text, @"Bravo Studio");
        XCTAssertEqualObjects(cell.status.text, page.rows.firstObject.badgeText);
        XCTAssertEqualObjects(cell.audience.text, page.rows.firstObject.audienceText);
        XCTAssertGreaterThan(CGRectGetMinX(cell.name.frame), CGRectGetMaxX(cell.cover.frame));
        XCTAssertLessThanOrEqual(CGRectGetMaxY(cell.name.frame), CGRectGetMinY(cell.creator.frame));
        XCTAssertLessThanOrEqual(CGRectGetMaxY(cell.creator.frame), CGRectGetMinY(cell.status.frame));
        XCTAssertLessThanOrEqual(CGRectGetMaxY(cell.status.frame), CGRectGetMinY(cell.audience.frame));
        XCTAssertLessThanOrEqual(CGRectGetMaxY(cell.audience.frame), CGRectGetHeight(cell.bounds));
    }
    LWPodcastCell *other = LWPodcastCell.new;
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    for (NSUInteger i = 5; i < page.rows.count; i++) {
        [page.grid.delegate collectionView:page.grid willDisplayCell:other forItemAtIndexPath:[page indexPathOfChannel:page.rows[i]]];
        XCTAssertTrue(other.creator.hidden);
        XCTAssertFalse(other.status.hidden);
        XCTAssertGreaterThan(other.status.text.length, 0u);
        XCTAssertEqualObjects(other.audience.text, page.rows[i].audienceText);
        XCTAssertEqual(other.cover.capsule.hidden, !page.rows[i].badgeText.length);
    }
    page.listenAction = ^UIAction *(LWChannel *channel) {
        return [UIAction actionWithTitle:channel.name image:nil identifier:nil handler:^(UIAction *action) {}];
    };
    UITabBarController *tabs = page.catalogTabs;
    UINavigationController *navigation = (UINavigationController *)tabs.selectedViewController;
    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:first];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)navigation.topViewController;
    XCTAssertEqualObjects(details.channelID, @"bravo");
    XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
    [self toggle:page];
    XCTAssertEqual(navigation.topViewController, details);
}

- (void)testAllMarksAndReuseInBothAppearances {
    LWCatalogViewController *page = [self catalog:@"grid"];
    LWPodcastCover *cover = [[LWPodcastCover alloc] initWithFrame:CGRectMake(0, 0, 115, 115)];
    NSArray *expected = @[@"LIVE", @"PRESHOW", @"BREAK", @"POSTSHOW", @"TEST", @"", @"", @"ONLINE"];
    for (NSNumber *style in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark)]) {
        cover.traitOverrides.userInterfaceStyle = style.integerValue;
        [cover updateTraitsIfNeeded];
        XCTAssertEqual(cover.traitCollection.userInterfaceStyle, style.integerValue);
        for (NSUInteger i = 0; i < page.rows.count; i++) {
            [cover showChannel:page.rows[i] favorite:YES];
            [cover layoutIfNeeded];
            XCTAssertEqualObjects(cover.word.text ?: @"", expected[i]);
            XCTAssertEqual(cover.capsule.hidden, ![expected[i] length]);
            XCTAssertFalse(cover.disc.hidden);
            XCTAssertEqualWithAccuracy(CGRectGetMaxX(cover.disc.frame), 120.08, 0.1);
            XCTAssertEqualWithAccuracy(CGRectGetMinY(cover.disc.frame), -8.46, 0.1);
            if (!cover.capsule.hidden) {
                XCTAssertLessThan(CGRectGetMaxX(cover.capsule.frame), CGRectGetMinX(cover.disc.frame));
                XCTAssertGreaterThanOrEqual(CGRectGetMinX(cover.capsule.frame), 0);
                XCTAssertEqualWithAccuracy(CGColorGetAlpha(cover.word.superview.layer.borderColor), style.integerValue == UIUserInterfaceStyleDark ? 1 : 0.4, 0.01);
            }
        }
        [cover showChannel:nil favorite:NO];
        XCTAssertEqualObjects(cover.marks, @"");
        XCTAssertNotNil(cover.artwork.image);
        XCTAssertEqual(cover.artwork.contentMode, UIViewContentModeCenter);
    }
}

/// Exercise an unusually wide status without adding it to the translation catalog.
- (void)testLongStatusStaysOnOneLineAboveTheFavorite {
    LWChannel *channel = [self catalog:@"grid"].rows[3];
    for (NSNumber *width in @[@108, @109, @115, @122]) {
        for (NSString *word in @[@"LIVE", @"POSTSHOW", @"POSPROGRAMA", @"AVANT-SHOW", @"YAYIN SONRASI"]) {
            CGFloat edge = width.doubleValue;
            LWPodcastCover *cover = [[LWPodcastCover alloc] initWithFrame:CGRectMake(0, 0, edge, edge)];
            [cover showChannel:channel favorite:YES];
            cover.word.text = word;
            [cover layoutIfNeeded];
            CGRect capsule = cover.capsule.frame, disc = cover.disc.frame;
            CGRect marks = CGRectUnion(capsule, disc);
            XCTAssertGreaterThanOrEqual(CGRectGetMinX(marks), 0, @"%@ %@", word, width);
            XCTAssertLessThan(CGRectGetMaxX(marks), edge + 12, @"%@ %@", word, width);
            XCTAssertLessThan(CGRectGetMaxY(marks), edge, @"%@ %@", word, width);
            XCTAssertFalse(CGRectIntersectsRect(capsule, disc), @"%@ %@", word, width);
            XCTAssertGreaterThanOrEqual(cover.word.font.pointSize, 11);
            CGFloat needed = [word sizeWithAttributes:@{NSFontAttributeName:cover.word.font}].width;
            XCTAssertGreaterThanOrEqual(CGRectGetWidth(cover.word.bounds), needed, @"%@ %@", word, width);
            /// Short words keep the thumb in the corner. A long word moves it below, on the same right edge.
            if ([word isEqual:@"LIVE"]) XCTAssertEqualWithAccuracy(CGRectGetMinY(disc), CGRectGetMinY(capsule), 0.01);
            if ([word isEqual:@"POSPROGRAMA"]) {
                XCTAssertGreaterThan(CGRectGetMinY(disc), CGRectGetMaxY(capsule));
                XCTAssertEqualWithAccuracy(CGRectGetMaxX(disc), CGRectGetMaxX(capsule), 0.01);
            }
        }
    }
}

/// UIKit may repeat paths, withdraw a subset or display a row before canceling it.
- (void)testPrefetchCancellationAndDisplayUseTheCurrentCatalog {
    LWCatalogViewController *page = [self catalog:@"grid"];
    UICollectionView *grid = page.grid;
    id<UICollectionViewDataSourcePrefetching> source = grid.prefetchDataSource;
    XCTAssertEqual((id)source, page);
    XCTAssertTrue(grid.isPrefetchingEnabled);
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    NSIndexPath *second = [NSIndexPath indexPathForItem:1 inSection:0];
    NSIndexPath *obsolete = [NSIndexPath indexPathForItem:page.rows.count inSection:0];
    [source collectionView:grid prefetchItemsAtIndexPaths:@[first, second, obsolete]];
    id<LWObservedPrefetch> token = page.prefetches[first];
    id<LWObservedPrefetch> other = page.prefetches[second];
    XCTAssertNotNil(token);
    XCTAssertNotNil(other);
    XCTAssertNil(page.prefetches[obsolete]);
    [source collectionView:grid prefetchItemsAtIndexPaths:@[first]];
    XCTAssertEqual(page.prefetches[first], token);
    [source collectionView:grid cancelPrefetchingForItemsAtIndexPaths:@[second, obsolete]];
    XCTAssertTrue(other.canceled);
    XCTAssertNil(page.prefetches[second]);
    XCTAssertFalse(token.canceled);
    LWPodcastCell *cell = LWPodcastCell.new;
    [grid.delegate collectionView:grid willDisplayCell:cell forItemAtIndexPath:first];
    XCTAssertTrue(token.canceled);
    XCTAssertNil(page.prefetches[first]);
    XCTAssertEqual(cell.cover.artwork.pixelLimit, token.pixels);
    XCTAssertEqual(cell.cover.artwork.revision, token.revision);
    [source collectionView:grid prefetchItemsAtIndexPaths:@[second]];
    other = page.prefetches[second];
    [page.catalog takeFetchedObjects:[[self catalog:@"grid"].rows valueForKey:@"parseObject"] error:nil];
    XCTAssertTrue(other.canceled);
    [source collectionView:grid prefetchItemsAtIndexPaths:@[second]];
    id<LWObservedPrefetch> fresh = page.prefetches[second];
    XCTAssertGreaterThan(fresh.revision, other.revision);
    [self selectLive:page];
    XCTAssertTrue(fresh.canceled);
}

/// The same physical thumbnail survives a layout switch. Details have their own larger target.
- (void)testSharedThumbnailTracksViewportAndDetailsUsePresentationScale {
    LWCatalogViewController *page = [self catalog:@"grid"];
    page.view.frame = CGRectMake(0, 0, 414, 540);
    page.view.traitOverrides.displayScale = 2;
    [page.view updateTraitsIfNeeded];
    [page.view layoutIfNeeded];
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    LWPodcastCell *tile = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:first];
    XCTAssertEqual(tile.cover.artwork.pixelLimit, 244u);
    [self toggle:page];
    LWPodcastCell *row = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:first];
    XCTAssertEqual(row.cover.artwork.pixelLimit, 244u);
    [page.grid.prefetchDataSource collectionView:page.grid prefetchItemsAtIndexPaths:@[first]];
    id<LWObservedPrefetch> token = page.prefetches[first];
    XCTAssertEqual(token.pixels, row.cover.artwork.pixelLimit);
    /// A narrow viewport makes the list cover wider than a grid column.
    page.view.frame = CGRectMake(0, 0, 320, 540);
    [page.view layoutIfNeeded];
    XCTAssertTrue(token.canceled);
    row = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:first];
    XCTAssertEqual(row.cover.artwork.pixelLimit, 216u);
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:first];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)navigation.topViewController;
    XCTAssertEqual(details.cover.artwork.pixelLimit, 390u);
    XCTAssertEqual(details.cover.artwork.revision, row.cover.artwork.revision);
}

/// Switching from a single visible list row to three tiles starts uncached covers immediately.
- (void)testSwitchingToGridRequestsNewlyVisibleArtworkWithoutDraggingOrRefreshing {
    /// Start empty so no grid cell can request artwork before the first list layout.
    LWCatalogViewController *fixture = [self catalog:@"loading"];
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:fixture.users defaults:nil
                                                                             refresh:^{ XCTFail(@"Layout changes must not fetch the catalog"); }];
    [page loadViewIfNeeded];
    page.grid.prefetchingEnabled = NO;
    [page.grid registerClass:LWArtworkFixtureCell.class forCellWithReuseIdentifier:NSStringFromClass(LWPodcastCell.class)];
    page.view.frame = CGRectMake(0, 0, 414, 180);
    [self toggle:page];
    [fixture.catalog takeFetchedObjects:[[self catalog:@"grid"].rows valueForKey:@"parseObject"] error:nil];
    [page.view layoutIfNeeded];
    /// This item has no cached image or pending request when it enters the grid.
    NSIndexPath *third = [NSIndexPath indexPathForItem:2 inSection:0];
    XCTAssertFalse([page.grid.indexPathsForVisibleItems containsObject:third]);
    [self toggle:page];
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:third]);
    LWPodcastCell *cell = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:third];
    LWDeferredArtwork *art = (LWDeferredArtwork *)cell.cover.artwork;
    XCTAssertEqualObjects(art.requested.lastPathComponent, page.rows[third.item].channelId);
    XCTAssertEqual(art.attempts, 1u);
}

/// Counters cannot restart failed or pending transfers. A fresh catalog allows one retry.
- (void)testExhaustedSourcesRetryOnceOnTheNextCatalogRevision {
    LWDeferredArtwork *art = LWDeferredArtwork.new;
    LWArtworkChannel *channel = [LWArtworkChannel channelWithObject:[PFObject objectWithClassName:kLWChannelClassName]];
    channel.parseObject.objectId = NSUUID.UUID.UUIDString;
    [art showArtworkForChannel:channel];
    art.revision++;
    [art showArtworkForChannel:channel];
    XCTAssertEqual(art.attempts, 1u);
    XCTestExpectation *finished = [self expectationWithDescription:@"Retry the same cover after both transfers fail"];
    art.reply(nil);
    dispatch_async(dispatch_get_main_queue(), ^{
        XCTAssertEqualObjects(art.requested, channel.coverartThumbnail200URL);
        art.reply(nil);
        dispatch_async(dispatch_get_main_queue(), ^{
            [art showArtworkForChannel:channel];
            [art showArtworkForChannel:channel];
            XCTAssertEqual(art.attempts, 2u);
            art.revision++;
            [art showArtworkForChannel:channel];
            [art showArtworkForChannel:channel];
            XCTAssertEqual(art.attempts, 3u);
            XCTAssertEqualObjects(art.requested, channel.coverartURL);
            [finished fulfill];
        });
    });
    [self waitForExpectations:@[finished] timeout:3];
}

- (void)testLateArtworkCannotReplaceTheNextPodcastOrItsFallback {
    LWDeferredArtwork *art = LWDeferredArtwork.new;
    LWArtworkChannel *first = [LWArtworkChannel channelWithObject:[PFObject objectWithClassName:kLWChannelClassName]];
    LWArtworkChannel *second = [LWArtworkChannel channelWithObject:[PFObject objectWithClassName:kLWChannelClassName]];
    first.parseObject.objectId = NSUUID.UUID.UUIDString;
    second.parseObject.objectId = NSUUID.UUID.UUIDString;
    [art showArtworkForChannel:first];
    void (^late)(UIImage *) = art.reply;
    [art showArtworkForChannel:second];
    XCTAssertEqualObjects(art.requested, second.coverartURL);
    UIImage *placeholder = art.image;
    UIImage *cover = [UIImage systemImageNamed:@"safari"];
    XCTestExpectation *finished = [self expectationWithDescription:@"The second podcast owns the fallback"];
    art.reply(nil);
    late([UIImage systemImageNamed:@"at"]);
    dispatch_async(dispatch_get_main_queue(), ^{
        XCTAssertEqual(art.image, placeholder);
        XCTAssertEqualObjects(art.requested, second.coverartThumbnail200URL);
        art.reply(cover);
        dispatch_async(dispatch_get_main_queue(), ^{
            XCTAssertEqual(art.image, cover);
            /// Rebinding after a refresh must keep a loaded fallback without restarting the primary.
            art.revision++;
            [art showArtworkForChannel:second];
            XCTAssertEqual(art.image, cover);
            XCTAssertEqual(art.attempts, 3u);
            [art showArtworkForChannel:nil];
            XCTAssertNotEqual(art.image, cover);
            [finished fulfill];
        });
    });
    [self waitForExpectations:@[finished] timeout:3];
}

- (void)testFirstFailureAndEmptyLiveFilterHaveWorkingRecoveryButtons {
    XCTAssertNil([LWCatalogViewController previewForMode:@"invalid"]);
    for (NSString *mode in @[@"error", @"empty", @"offline"]) {
        LWCatalogViewController *page = [self catalog:mode];
        if ([mode isEqual:@"offline"]) [self selectLive:page];
        XCTAssertTrue(page.grid.hidden);
        XCTAssertTrue(page.warning.hidden);
        UIStackView *stack = (UIStackView *)page.message.subviews.firstObject;
        UIButton *button = (UIButton *)stack.arrangedSubviews.lastObject;
        XCTAssertTrue([button isKindOfClass:UIButton.class]);
        [self activate:button page:page event:UIControlEventTouchUpInside];
        XCTAssertNil(page.message);
        XCTAssertFalse(page.grid.hidden);
        XCTAssertEqual(page.rows.count, [mode isEqual:@"offline"] ? 3u : 8u);
    }
}

- (void)testForeignSessionAndCatalogFailuresCannotReplaceThePreview {
    LWCatalogViewController *page = [self catalog:@"grid"];
    LWCatalogViewController *pending = [self catalog:@"loading"];
    LWCatalogMessageView *message = pending.message;
    XCTAssertNotNil(message);
    [page loadingFailed];
    [pending loadingFailed];
    [self catalog:@"error"];
    XCTAssertTrue(page.warning.hidden);
    XCTAssertEqual(page.rows.count, 8u);
    XCTAssertEqual(pending.message, message);
}

- (void)testRecoveryFailureBeforeViewLoadAndAfterFirstResult {
    LWCatalogViewController *fixture = [self catalog:@"loading"];
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:fixture.users defaults:nil refresh:^{}];
    NSError *error = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveryFailedNotification object:error];
    [page loadViewIfNeeded];
    UIStackView *stack = (UIStackView *)page.message.subviews.firstObject;
    XCTAssertTrue([stack.arrangedSubviews.lastObject isKindOfClass:UIButton.class]);
    XCTAssertTrue(page.warning.hidden);
    NSArray *rows = [[self catalog:@"grid"].rows valueForKey:@"parseObject"];
    [fixture.catalog takeFetchedObjects:rows error:nil];
    XCTAssertNil(page.message);
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveryFailedNotification object:error];
    XCTAssertFalse(page.warning.hidden);
    XCTAssertTrue(fixture.warning.hidden);
    XCTAssertEqual(page.rows.count, rows.count);
    [fixture.catalog takeFetchedObjects:rows error:nil];
    XCTAssertTrue(page.warning.hidden);
}

- (void)testPendingSessionRetryWaitsForTheSceneAndDoesNotRefreshTwice {
    LWCatalogViewController *fixture = [self catalog:@"loading"];
    LWRecoveryUsers *users = [[LWRecoveryUsers alloc] initSingleton];
    users.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    __block NSInteger refreshes = 0;
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:users defaults:nil refresh:^{ refreshes++; }];
    [page loadViewIfNeeded];
    UIStackView *stack = (UIStackView *)page.message.subviews.firstObject;
    UIButton *retry = (UIButton *)stack.arrangedSubviews.lastObject;
    XCTAssertTrue([retry isKindOfClass:UIButton.class]);
    users.pending = YES;
    [self activate:retry page:page event:UIControlEventTouchUpInside];
    XCTAssertEqual(users.attempts, 0);
    users.pending = NO;
    [self activate:retry page:page event:UIControlEventTouchUpInside];
    [self activate:retry page:page event:UIControlEventTouchUpInside];
    XCTAssertEqual(users.attempts, 1);
    XCTAssertEqual(refreshes, 0);
    NSArray *rows = [[self catalog:@"grid"].rows valueForKey:@"parseObject"];
    [fixture.catalog takeFetchedObjects:rows error:nil];
    XCTAssertFalse(page.warning.hidden);
    users.pending = NO;
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveryFailedNotification object:users.failure];
    [self activate:page.warning page:page event:UIControlEventTouchUpInside];
    XCTAssertEqual(users.attempts, 2);
    XCTAssertFalse(page.warning.hidden);
    users.pending = NO;
    users.failure = nil;
    [NSNotificationCenter.defaultCenter postNotificationName:LWUserSessionRecoveredNotification object:nil];
    XCTAssertEqual(refreshes, 0);
    XCTAssertFalse(page.warning.hidden);
    [fixture.catalog takeFetchedObjects:rows error:nil];
    XCTAssertTrue(page.warning.hidden);
    [self activate:page.grid.refreshControl page:page event:UIControlEventValueChanged];
    XCTAssertEqual(refreshes, 1);
}

/// Signing out dismisses a previous warning before the new guest's catalog request completes.
- (void)testLogoutClearsPreviousCatalogWarningAndPreservesVisibleRows {
    LWCatalogViewController *page = [self catalog:@"refresh"];
    NSArray *rows = page.rows;
    XCTAssertFalse(page.warning.hidden);
    XCTAssertNotNil(page.catalog.lastError);
    id<LWMutablePreviewSession> session = (id<LWMutablePreviewSession>)page.users;
    session.guest = [[LWOfflineListener alloc] initWithClassName:PFUser.parseClassName];
    [NSNotificationCenter.defaultCenter postNotificationName:LWLogOutNotification object:nil];
    XCTAssertNil(page.catalog.lastError);
    XCTAssertTrue(page.warning.hidden);
    XCTAssertEqualObjects(page.rows, rows);
    XCTAssertNil(page.message);
    NSError *offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [page.catalog takeFetchedObjects:nil error:offline];
    XCTAssertEqual(page.catalog.lastError, offline);
    XCTAssertFalse(page.warning.hidden);
    XCTAssertEqualObjects(page.rows, rows);
}

- (void)testFailedRefreshKeepsPositionAndRetryClearsWarning {
    LWCatalogViewController *page = [self catalog:@"grid"];
    /// A short viewport keeps 240 points within the three-row content extent.
    page.view.frame = CGRectMake(0, 0, 393, 260);
    [page.view layoutIfNeeded];
    LWScroll(page, 240);
    [page.grid layoutIfNeeded];
    NSArray *rows = page.rows;
    NSError *offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [page.catalog takeFetchedObjects:nil error:offline];
    [page.view layoutIfNeeded];
    XCTAssertEqual(page.rows, rows);
    XCTAssertFalse(page.warning.hidden);
    XCTAssertEqual(page.readingOffset, 240);
    [self activate:page.warning page:page event:UIControlEventTouchUpInside];
    [page.view layoutIfNeeded];
    XCTAssertTrue(page.warning.hidden);
    XCTAssertEqual(page.readingOffset, 240);
}

/// Each tab keeps its own query and viewport. No system window or keyboard is required.
- (void)testSearchSpansTheCatalogAndPreservesTabPositions {
    LWCatalogViewController *page = [self catalog:@"grid"];
    UITabBarController *tabs = page.catalogTabs;
    UINavigationController *searchStack = (UINavigationController *)tabs.viewControllers[2];
    LWCatalogViewController *search = (LWCatalogViewController *)searchStack.viewControllers.firstObject;
    [self selectLive:page];
    page.view.frame = CGRectMake(0, 0, 393, 210);
    [page.view layoutIfNeeded];
    LWScroll(page, 61);
    tabs.selectedIndex = 2;
    search.view.frame = page.view.frame;
    [search.view layoutIfNeeded];
    XCTAssertEqual(search.rows.count, 8u);
    XCTAssertNil(search.filter);
    search.searchField.text = @"DéLTA";
    [self activate:search.searchField page:search event:UIControlEventEditingChanged];
    XCTAssertEqual(search.rows.count, 1u);
    XCTAssertEqual(search.rows.firstObject, [page.catalog loadedChannelWithId:@"delta"]);
    search.searchField.text = @"STUDIO";
    [self activate:search.searchField page:search event:UIControlEventEditingChanged];
    XCTAssertEqualObjects(search.rows, @[page.rows.firstObject]);
    /// Turkish lowercases I to a dotless ı and capitalizes i to a dotted İ.
    for (NSString *query in @[@"studıo", @"STUDİO"]) {
        search.searchField.text = query;
        [self activate:search.searchField page:search event:UIControlEventEditingChanged];
        XCTAssertEqualObjects(search.rows, @[page.rows.firstObject], @"%@", query);
    }
    search.searchField.text = @"absent";
    [self activate:search.searchField page:search event:UIControlEventEditingChanged];
    XCTAssertEqual(search.rows.count, 0u);
    UIStackView *empty = (UIStackView *)search.message.subviews.firstObject;
    [self activate:(UIButton *)empty.arrangedSubviews.lastObject page:search event:UIControlEventTouchUpInside];
    XCTAssertEqual(search.searchField.text.length, 0u);
    XCTAssertEqual(search.rows.count, 8u);
    XCTAssertNil(search.message);
    search.searchField.text = @"a";
    [self activate:search.searchField page:search event:UIControlEventEditingChanged];
    [search.view layoutIfNeeded];
    LWScroll(search, 39);
    tabs.selectedIndex = 0;
    XCTAssertEqual(page.filter.selectedSegmentIndex, 0);
    XCTAssertEqual(page.rows.count, 5u);
    XCTAssertEqual(page.readingOffset, 61);
    tabs.selectedIndex = 2;
    XCTAssertEqualObjects(search.searchField.text, @"a");
    XCTAssertEqual(search.readingOffset, 39);
}

/**
 Gives the first published show a local playback identity without touching the application defaults.
 @param page Root of the detached test catalog.
 @returns An idle player that never starts audio or sends a request.
 */
- (LWLivePlayer *)offlinePlayerForPage:(LWCatalogViewController *)page {
    /// A unique domain keeps even channel-specific levels local to this test.
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    page.catalog.liveChannels.firstObject.parseObject[LWChannelFieldStreamUrl] = @"https://media.invalid/broadcast";
    return LWOfflineCatalogPlayer(page.catalog, defaults);
}

/// The fixture's original eight objects are the last successful publication in the simulated outage.
- (LWCatalogViewController *)broadcastPage {
    LWCatalogViewController *fixture = [self catalog:@"grid"];
    LWBroadcastCatalog *catalog = [[LWBroadcastCatalog alloc] initSingleton];
    catalog.users = fixture.users;
    [catalog takeFetchedObjects:[fixture.rows valueForKey:@"parseObject"] error:nil];
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:catalog userManager:fixture.users defaults:nil refresh:^{
        XCTFail(@"Rendering a state change must not request the catalog.");
    }];
    page.sortOrder = LWActivityOrderFollowers;
    return page;
}

/// The original Parse object still says live. Every tab must show and announce the offline presentation.
- (void)testOfflineEventSurvivesFailedRefreshAcrossTabsAndDetails {
    LWCatalogViewController *root = [self broadcastPage];
    LWBroadcastCatalog *catalog = (LWBroadcastCatalog *)root.catalog;
    LWLivePlayer *player = [self offlinePlayerForPage:root];
    UITabBarController *tabs = [root catalogTabsWithPlayer:player];
    LWChannel *show = catalog.liveChannels.firstObject;
    PFObject *original = show.parseObject;
    NSString *listeners = show.audienceText;
    NSString *live = show.badgeText;
    NSString *followers = [NSString localizedStringWithFormat:NSLocalizedString(@"%ld followers", @"Podcast followers"), (long)show.followerCount];
    XCTAssertTrue([player requestIdentifier:show.channelId]);
    for (UINavigationController *stack in tabs.viewControllers) {
        LWCatalogViewController *page = (LWCatalogViewController *)stack.viewControllers.firstObject;
        page.view.frame = CGRectMake(0, 0, 414, 896);
        [page.view layoutIfNeeded];
        if (page.favoriteHeading) [self toggle:page];
        if (page.searchField) {
            page.searchField.text = show.podcastTitle;
            [self activate:page.searchField page:page event:UIControlEventEditingChanged];
        }
        XCTAssertEqual(page.rows.firstObject, show);
        [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
        LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
        XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
        XCTAssertEqualObjects(details.audience.text, listeners);
        XCTAssertTrue(details.lastActivity.hidden);
    }
    [catalog announce:@"offline" forChannel:show];
    XCTAssertNotNil(catalog.lastError);
    XCTAssertNil(player.currentChannel);
    XCTAssertTrue(tabs.mini.hidden);
    XCTAssertFalse([player canPlayIdentifier:show.channelId]);
    XCTAssertEqual([catalog loadedChannelWithId:show.channelId], show);
    XCTAssertEqual(show.parseObject, original);
    XCTAssertEqualObjects(original[LWChannelFieldState], @"live");
    XCTAssertEqual(catalog.liveChannels.count, 4u);
    /// The show has just ended and leads the recent podcasts.
    XCTAssertEqualObjects([root indexPathOfChannel:show], [NSIndexPath indexPathForItem:0 inSection:LWActivitySectionRecent]);
    for (UINavigationController *stack in tabs.viewControllers) {
        LWCatalogViewController *page = (LWCatalogViewController *)stack.viewControllers.firstObject;
        LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
        XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
        XCTAssertTrue(details.badge.hidden);
        XCTAssertTrue(details.followed);
        XCTAssertEqualObjects(details.audience.text, followers);
        /// The open details name the day as soon as the show ends.
        NSString *today = [show lastActivityDayWithLocale:LWAppLanguage.locale];
        XCTAssertGreaterThan(today.length, 0u);
        XCTAssertEqualObjects(details.lastActivity.accessibilityValue, today);
        XCTAssertFalse(details.lastActivity.hidden);
        XCTAssertFalse(page.warning.hidden);
        if (page.favoriteHeading) XCTAssertEqualObjects(page.favoriteHeading.accessibilityValue, @"3");
        if (page.searchField) XCTAssertEqualObjects(page.rows, @[show]);
        /// Use the collection's current cell after the move, including a search result that stays in place.
        [page.view layoutIfNeeded];
        NSIndexPath *path = [page indexPathOfChannel:show];
        XCTAssertNotNil(path);
        if (!path) continue;
        [page.grid scrollToItemAtIndexPath:path atScrollPosition:UICollectionViewScrollPositionCenteredVertically animated:NO];
        [page.grid layoutIfNeeded];
        LWPodcastCell *cell = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:path];
        XCTAssertEqualObjects(cell.accessibilityIdentifier, show.channelId);
        XCTAssertTrue(cell.cover.capsule.hidden);
        XCTAssertFalse(cell.cover.disc.hidden);
        XCTAssertEqualObjects(cell.audience.text, followers);
        XCTAssertTrue([cell.accessibilityValue containsString:followers]);
        XCTAssertFalse([cell.accessibilityValue containsString:listeners]);
        XCTAssertFalse([cell.accessibilityValue containsString:live]);
        if (page.favoriteHeading) {
            XCTAssertEqualObjects(cell.status.text, NSLocalizedString(@"Offline", @"Podcast is offline"));
            XCTAssertTrue([cell.accessibilityValue containsString:cell.status.text]);
        }
    }
    [self selectLive:root];
    XCTAssertEqual(root.rows.count, 4u);
    XCTAssertFalse([root.rows containsObject:show]);
    XCTAssertTrue([[root.filter titleForSegmentAtIndex:1] containsString:@"(8)"]);
    [catalog announce:@"live" forChannel:show];
    XCTAssertEqual(catalog.requests, 2u);
    XCTAssertEqual(root.rows.firstObject, show);
    XCTAssertTrue([player canPlayIdentifier:show.channelId]);
    XCTAssertNil(player.currentChannel);
    for (UINavigationController *stack in tabs.viewControllers) {
        LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
        XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
        XCTAssertTrue([details.badge.accessibilityLabel containsString:live]);
        XCTAssertEqualObjects(details.audience.text, listeners);
    }
}

/// A reachable server is offline for playback. A test broadcast is live until a fresh catalog says otherwise.
- (void)testOnlineAndTestEventsReconcileCountsAndSuccessfulPublication {
    LWCatalogViewController *root = [self broadcastPage];
    LWBroadcastCatalog *catalog = (LWBroadcastCatalog *)root.catalog;
    LWLivePlayer *player = [self offlinePlayerForPage:root];
    UITabBarController *tabs = [root catalogTabsWithPlayer:player];
    [root loadViewIfNeeded];
    [self selectLive:root];
    LWChannel *show = root.rows.firstObject;
    [root.grid.delegate collectionView:root.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers.firstObject;
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    [catalog announce:@"offline" forChannel:show];
    [catalog announce:@"online" forChannel:show];
    XCTAssertFalse([root.rows containsObject:show]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    XCTAssertEqualObjects(details.badge.text, [catalog loadedChannelWithId:@"zebra"].badgeText.localizedUppercaseString);
    [catalog handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:show.channelId,
        LWChannelFieldState:@"online", LWChannelFieldFollowerCount:@91, LWChannelFieldListenerCount:@42}];
    XCTAssertTrue([details.audience.text containsString:@"91"]);
    XCTAssertEqual(catalog.requests, 2u);
    [catalog announce:@"test" forChannel:show];
    XCTAssertEqual(root.rows.firstObject, show);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
    XCTAssertEqualObjects(details.badge.text, [catalog loadedChannelWithId:@"alpha"].badgeText.localizedUppercaseString);
    XCTAssertTrue([details.audience.text containsString:@"42"]);
    XCTAssertTrue([player requestIdentifier:show.channelId]);
    LWFullPlayerViewController *full = tabs.fullPlayer;
    [full loadViewIfNeeded];
    [catalog announce:@"break" forChannel:show];
    XCTAssertEqual(player.currentChannel, show);
    XCTAssertEqualObjects(full.badge.text, [catalog loadedChannelWithId:@"echo"].badgeText.localizedUppercaseString);
    XCTAssertEqualObjects(full.badge.accessibilityLabel, details.badge.accessibilityLabel);
    XCTAssertEqual(catalog.requests, 4u);
    XCTAssertEqualObjects(show.parseObject[LWChannelFieldState], @"live");
    /// A successful result owns both the new state and the new audience for the original identity.
    PFObject *fresh = [self catalog:@"grid"].rows.firstObject.parseObject;
    fresh[LWChannelFieldState] = @"offline";
    fresh[LWChannelFieldFollowerCount] = @27;
    [catalog takeFetchedObjects:@[fresh] error:nil];
    XCTAssertEqual([catalog loadedChannelWithId:show.channelId], show);
    XCTAssertEqual(show.parseObject, fresh);
    XCTAssertTrue(root.warning.hidden);
    XCTAssertEqual(root.rows.count, 0u);
    XCTAssertNotNil(root.message);
    XCTAssertTrue([[root.filter titleForSegmentAtIndex:1] containsString:@"(1)"]);
    XCTAssertTrue(details.badge.hidden);
    XCTAssertTrue([details.audience.text containsString:@"27"]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    XCTAssertNil(player.currentChannel);
}

/// One break event changes the audience and moves Bravo below every other live podcast.
- (void)testBreakEventPublishesBothCountsAndOrderBeforeFailedRefresh {
    LWCatalogViewController *root = [self broadcastPage];
    LWBroadcastCatalog *catalog = (LWBroadcastCatalog *)root.catalog;
    LWChannel *show = catalog.liveChannels.firstObject;
    show.listenerCount = 42;
    LWLivePlayer *player = [self offlinePlayerForPage:root];
    UITabBarController *tabs = [root catalogTabsWithPlayer:player];
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers.firstObject;
    UINavigationController *savedStack = (UINavigationController *)tabs.viewControllers[1];
    LWCatalogViewController *saved = (LWCatalogViewController *)savedStack.viewControllers.firstObject;
    [saved loadViewIfNeeded];
    [root loadViewIfNeeded];
    [self selectLive:root];
    XCTAssertEqual(saved.rows.firstObject, show);
    [root.grid.delegate collectionView:root.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    XCTAssertTrue([player requestIdentifier:show.channelId]);
    LWFullPlayerViewController *full = tabs.fullPlayer;
    [full loadViewIfNeeded];
    XCTAssertTrue([full.listeners.text containsString:@"42"]);
    /// A synchronous observer must already see both counts and the new ordering on the first notification.
    __block NSUInteger announcements = 0;
    id token = [NSNotificationCenter.defaultCenter addObserverForName:LWPushNotificationChannelStateUpdated object:catalog queue:nil usingBlock:^(NSNotification *note) {
        announcements++;
        XCTAssertEqual(show.state, LWChannelStateBreak);
        XCTAssertEqual(show.listenerCount, 17);
        XCTAssertEqual(show.followerCount, 1);
        XCTAssertEqual(catalog.liveChannels.lastObject, show);
    }];
    [catalog handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:show.channelId,
        LWChannelFieldState:@"break", LWChannelFieldListenerCount:@17, LWChannelFieldFollowerCount:@1}];
    [NSNotificationCenter.defaultCenter removeObserver:token];
    XCTAssertEqual(announcements, 1u);
    XCTAssertEqual(catalog.requests, 1u);
    XCTAssertEqual(root.rows.count, 5u);
    XCTAssertEqual(root.rows.lastObject, show);
    XCTAssertEqualObjects([saved.rows valueForKey:@"channelId"], (@[@"golf", @"bravo", @"foxtrot"]));
    XCTAssertTrue([details.audience.text containsString:@"17"]);
    XCTAssertEqualObjects(details.badge.text, [catalog loadedChannelWithId:@"echo"].badgeText.localizedUppercaseString);
    XCTAssertEqualObjects(full.badge.text, details.badge.text);
    XCTAssertEqualObjects(full.listeners.text, details.audience.text);
    XCTAssertTrue([tabs.mini.open.accessibilityValue containsString:details.audience.text]);
    [catalog takeFetchedObjects:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
    XCTAssertNotNil(catalog.lastError);
    XCTAssertEqual(player.currentChannel, show);
    XCTAssertEqual(show.state, LWChannelStateBreak);
    XCTAssertEqual(show.listenerCount, 17);
    XCTAssertEqual(show.followerCount, 1);
    XCTAssertEqual(root.rows.lastObject, show);
    XCTAssertTrue([full.listeners.text containsString:@"17"]);
    XCTAssertEqualObjects(details.audience.text, full.listeners.text);
    XCTAssertEqualObjects(show.parseObject[LWChannelFieldState], @"live");
    XCTAssertEqualObjects(show.parseObject[LWChannelFieldListenerCount], @42);
    XCTAssertEqualObjects(show.parseObject[LWChannelFieldFollowerCount], @12);
    /// A later partial event wins only for the field it supplies.
    [catalog handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:show.channelId, LWChannelFieldFollowerCount:@91}];
    XCTAssertEqual(show.followerCount, 91);
    XCTAssertEqual(root.rows.firstObject, show);
    XCTAssertEqual(saved.rows.firstObject, show);
    XCTAssertEqual(show.listenerCount, 17);
    [catalog handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:show.channelId, LWChannelFieldListenerCount:@23}];
    XCTAssertTrue([details.audience.text containsString:@"23"]);
    XCTAssertEqualObjects(full.listeners.text, details.audience.text);
    XCTAssertTrue([tabs.mini.open.accessibilityValue containsString:details.audience.text]);
    XCTAssertEqual(catalog.requests, 1u);
    [player stop];
}

/// Stopping the subscription cancels catch-up while a late response still owes the scene its newer fields.
- (void)testStopListeningPreservesOfflineEventUntilFreshForegroundSuccess {
    LWCatalogViewController *root = [self broadcastPage];
    LWBroadcastCatalog *catalog = (LWBroadcastCatalog *)root.catalog;
    LWLivePlayer *player = [self offlinePlayerForPage:root];
    UITabBarController *tabs = [root catalogTabsWithPlayer:player];
    [root loadViewIfNeeded];
    [self selectLive:root];
    LWChannel *show = root.rows.firstObject;
    [root.grid.delegate collectionView:root.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers.firstObject;
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    XCTAssertTrue([player requestIdentifier:show.channelId]);
    /// This detached response predates the offline event but contains an unrelated metadata change.
    PFObject *older = [self catalog:@"grid"].rows.firstObject.parseObject;
    older[LWChannelFieldStreamUrl] = show.streamURL.absoluteString;
    older[LWChannelFieldCreator] = @"Updated studio";
    [catalog startListening];
    [catalog refreshWithCompletion:nil];
    [catalog handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:show.channelId, LWChannelFieldState:@"offline"}];
    [catalog handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{kLWChannelObjectIdKey:show.channelId,
        LWChannelFieldListenerCount:@0, LWChannelFieldFollowerCount:@73}];
    XCTAssertNil(player.currentChannel);
    XCTAssertEqual(show.state, LWChannelStateOffline);
    XCTAssertEqual(catalog.requests, 1u);
    [catalog stopListening];
    [catalog takeFetchedObjects:@[older] error:nil];
    XCTAssertEqual(catalog.requests, 1u);
    XCTAssertEqual([catalog loadedChannelWithId:show.channelId], show);
    XCTAssertEqualObjects(show.creator, @"Updated studio");
    XCTAssertEqual(show.state, LWChannelStateOffline);
    XCTAssertEqual(show.listenerCount, 0);
    XCTAssertEqual(show.followerCount, 73);
    XCTAssertFalse([player canPlayIdentifier:show.channelId]);
    XCTAssertEqual(root.rows.count, 0u);
    XCTAssertTrue(details.badge.hidden);
    XCTAssertTrue([details.audience.text containsString:@"73"]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    [catalog startListening];
    [catalog refreshWithCompletion:nil];
    [catalog takeFetchedObjects:nil error:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
    XCTAssertNotNil(catalog.lastError);
    XCTAssertEqual(catalog.requests, 2u);
    XCTAssertEqual(show.state, LWChannelStateOffline);
    XCTAssertTrue([details.audience.text containsString:@"73"]);
    XCTAssertFalse([player canPlayIdentifier:show.channelId]);
    /// Only the next fresh response can restore the action. It cannot restart playback.
    PFObject *fresh = [self catalog:@"grid"].rows.firstObject.parseObject;
    fresh[LWChannelFieldStreamUrl] = show.streamURL.absoluteString;
    fresh[LWChannelFieldListenerCount] = @26;
    [catalog refreshWithCompletion:nil];
    [catalog takeFetchedObjects:@[fresh] error:nil];
    XCTAssertEqual(catalog.requests, 3u);
    XCTAssertNil(catalog.lastError);
    XCTAssertEqual(root.rows.firstObject, show);
    XCTAssertEqual(show.state, LWChannelStateLive);
    XCTAssertEqual(show.followerCount, [fresh[LWChannelFieldFollowerCount] integerValue]);
    XCTAssertTrue([details.audience.text containsString:@"26"]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
    XCTAssertTrue([player canPlayIdentifier:show.channelId]);
    XCTAssertNil(player.currentChannel);
    [catalog stopListening];
}

/// A late live response must respect the explicit fields of a `leave` or any other membership event.
- (void)testExplicitOfflineOnLeaveAndOtherEventsSurvivesLateResponseAfterStopListening {
    /// Each operation arrives during a separate request for an already published podcast.
    for (NSNumber *operation in @[@(LWLiveQueryEventLeave), @(LWLiveQueryEventEnter), @(LWLiveQueryEventCreate), @(LWLiveQueryEventDelete)]) {
        /// The fixture counts requests and never opens a socket.
        LWBroadcastCatalog *catalog = (LWBroadcastCatalog *)[self broadcastPage].catalog;
        /// Keep the published identity across the late response.
        LWChannel *show = catalog.liveChannels.firstObject;
        /// Capture both values before the manager merges the event into the detached response.
        NSInteger originalListeners = show.listenerCount;
        NSInteger fetchedListeners = originalListeners + 1;
        /// The event changes only the follower count and state.
        PFObject *older = [self catalog:@"grid"].rows.firstObject.parseObject;
        older[LWChannelFieldListenerCount] = @(fetchedListeners);
        [catalog startListening];
        [catalog refreshWithCompletion:nil];
        [catalog handleLiveQueryEvent:operation.integerValue forChannelObject:@{kLWChannelObjectIdKey:show.channelId,
            LWChannelFieldState:@"offline", LWChannelFieldFollowerCount:@73}];
        XCTAssertEqual(show.state, LWChannelStateOffline);
        XCTAssertEqual(show.followerCount, 73);
        XCTAssertEqual(show.listenerCount, originalListeners);
        [catalog stopListening];
        [catalog takeFetchedObjects:@[older] error:nil];
        XCTAssertEqual(catalog.requests, 1u);
        XCTAssertEqual([catalog loadedChannelWithId:show.channelId], show);
        XCTAssertEqual(show.state, LWChannelStateOffline, @"Event %@", operation);
        XCTAssertEqual(catalog.liveChannels.count, 0u);
        XCTAssertEqual(show.followerCount, 73);
        XCTAssertEqual(show.listenerCount, fetchedListeners);
    }
}

/// A failed write from the full player keeps the last choice in every tab until either surface retries it.
- (void)testFullPlayerFavoritesRetryLastRemovalAndLiveCounts {
    LWCatalogViewController *fixture = [self catalog:@"grid"];
    LWRecoveryUsers *users = [[LWRecoveryUsers alloc] initSingleton];
    users.guest = [[LWOfflineListener alloc] initWithClassName:PFUser.parseClassName];
    users.guest.objectId = NSUUID.UUID.UUIDString;
    users.guest.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:users defaults:nil refresh:^{
        XCTFail(@"Player and favorite actions must never fetch the catalog.");
    }];
    page.sortOrder = LWActivityOrderFollowers;
    LWLivePlayer *player = [self offlinePlayerForPage:page];
    UITabBarController *tabs = [page catalogTabsWithPlayer:player];
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers.firstObject;
    UINavigationController *second = (UINavigationController *)tabs.viewControllers[1];
    LWCatalogViewController *saved = (LWCatalogViewController *)second.viewControllers.firstObject;
    [saved loadViewIfNeeded];
    [page loadViewIfNeeded];
    LWChannel *show = page.rows.firstObject;
    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    XCTAssertTrue([player requestIdentifier:show.channelId]);
    LWFullPlayerViewController *full = tabs.fullPlayer;
    [full loadViewIfNeeded];
    UIView *listen = details.actions.arrangedSubviews.firstObject;
    XCTAssertFalse(full.followed);
    XCTAssertEqualObjects(full.thumb.configuration.image, [UIImage systemImageNamed:@"hand.thumbsup"]);
    [self activate:full.thumb page:full event:UIControlEventTouchUpInside];
    XCTAssertEqualObjects(saved.rows, @[show]);
    XCTAssertEqualObjects(saved.favoriteHeading.accessibilityValue, @"1");
    XCTAssertTrue(details.followed);
    XCTAssertTrue(full.followed);
    XCTAssertEqualObjects(full.badge.accessibilityLabel, details.badge.accessibilityLabel);
    UIButton *remove = (UIButton *)details.actions.arrangedSubviews.lastObject;
    XCTAssertEqualObjects(full.thumb.accessibilityLabel, remove.accessibilityLabel);
    XCTAssertEqualObjects(full.thumb.configuration.image, [UIImage systemImageNamed:@"hand.thumbsup.fill"]);
    XCTAssertFalse(full.retry.hidden);
    XCTAssertFalse(details.retry.hidden);
    XCTAssertFalse(saved.warning.hidden);
    XCTAssertEqualObjects(full.retry.configuration.subtitle, details.retry.configuration.subtitle);
    users.guest.failure = nil;
    [self activate:full.retry page:full event:UIControlEventTouchUpInside];
    XCTAssertTrue(full.retry.hidden);
    XCTAssertTrue(details.retry.hidden);
    XCTAssertTrue(saved.warning.hidden);
    XCTAssertTrue([users.guest isSubscribedToChannel:show]);
    /// The manager publishes audience changes independently of the subscription write.
    show.listenerCount++;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil
                                                    userInfo:@{kUserInfoChannelIdKey:show.channelId}];
    XCTAssertEqualObjects(full.listeners.text, show.audienceText);
    XCTAssertEqualObjects(details.audience.text, full.listeners.text);
    XCTAssertTrue([tabs.mini.open.accessibilityValue containsString:show.audienceText]);
    [self activate:remove page:details event:UIControlEventTouchUpInside];
    XCTAssertFalse(full.followed);
    XCTAssertNotNil(saved.message);
    XCTAssertEqualObjects(saved.favoriteHeading.accessibilityValue, @"0");
    UIButton *add = (UIButton *)details.actions.arrangedSubviews.lastObject;
    XCTAssertEqualObjects(full.thumb.accessibilityLabel, add.accessibilityLabel);
    /// A new choice updates the thumb in place, so the listen button beside it never flickers.
    XCTAssertEqual(add, remove);
    XCTAssertEqual(details.actions.arrangedSubviews.firstObject, listen);
    XCTAssertEqualObjects(add.configuration.image, [UIImage systemImageNamed:@"hand.thumbsup"]);
    users.guest.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:nil];
    [self activate:add page:details event:UIControlEventTouchUpInside];
    XCTAssertFalse(full.retry.hidden);
    XCTAssertTrue(full.followed);
    users.guest.failure = nil;
    [self activate:details.retry page:details event:UIControlEventTouchUpInside];
    XCTAssertTrue(full.retry.hidden);
    [self activate:full.thumb page:full event:UIControlEventTouchUpInside];
    XCTAssertFalse(details.followed);
    XCTAssertNotNil(saved.message);
    XCTAssertEqual(saved.rows.count, 0u);
    XCTAssertTrue(second.tabBarItem.enabled);
    XCTAssertEqual(player.currentChannel, show);
    [player stop];
}

/// A hidden XR-sized host exercises real UIKit tab geometry without a simulator app or an audio device.
- (void)testXRPlayerInsetsKeepLastRowAboveTabBarAndRestoreOnStop {
    /// Both layouts use the same viewport and the same attached accessory.
    LWCatalogViewController *page = [LWCatalogViewController previewForMode:@"grid"];
    page.sortOrder = LWActivityOrderFollowers;
    LWLivePlayer *player = [self offlinePlayerForPage:page];
    UITabBarController *tabs = [page catalogTabsWithPlayer:player];
    UIWindow *host = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 414, 896)];
    tabs.view.frame = host.bounds;
    tabs.view.traitOverrides.displayScale = 2;
    tabs.view.traitOverrides.horizontalSizeClass = UIUserInterfaceSizeClassCompact;
    tabs.view.traitOverrides.preferredContentSizeCategory = UIContentSizeCategoryLarge;
    [host addSubview:tabs.view];
    [tabs.view layoutIfNeeded];
    [page loadViewIfNeeded];
    [page.view layoutIfNeeded];
    CGFloat original = page.grid.adjustedContentInset.bottom;
    /// Covers continue behind the system bar to the edge of the screen.
    XCTAssertEqualWithAccuracy(CGRectGetMaxY(page.grid.frame), CGRectGetHeight(page.view.bounds), 0.5);
    XCTAssertTrue(host.hidden);
    XCTAssertGreaterThan(original, 0);
    XCTAssertTrue(tabs.mini.hidden);
    XCTAssertTrue([player requestIdentifier:page.rows.firstObject.channelId]);
    [tabs.view layoutIfNeeded];
    [page.view layoutIfNeeded];
    UICollectionView *grid = page.grid;
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    NSIndexPath *last = [page indexPathOfChannel:page.rows.lastObject];
    /// Either layout must let the last item scroll fully into view on a short viewport.
    [grid scrollToItemAtIndexPath:last atScrollPosition:UICollectionViewScrollPositionBottom animated:NO];
    [grid layoutIfNeeded];
    CGRect tile = [grid convertRect:[grid layoutAttributesForItemAtIndexPath:last].frame toView:tabs.view];
    /// Only the part above the mini player counts as readable.
    CGRect gridViewport = [grid convertRect:UIEdgeInsetsInsetRect(grid.bounds, grid.adjustedContentInset) toView:tabs.view];
    NSLog(@"XR lastTile=%@ gridViewport=%@ gridContent=%@", NSStringFromCGRect(tile), NSStringFromCGRect(gridViewport), NSStringFromCGSize(grid.contentSize));
    XCTAssertTrue([grid.indexPathsForVisibleItems containsObject:last]);
    XCTAssertLessThanOrEqual(CGRectGetMaxY(gridViewport), CGRectGetMinY(tabs.mini.frame) + 0.5);
    XCTAssertTrue(CGRectContainsRect(CGRectInset(gridViewport, -0.5, -0.5), tile));
    [self toggle:page];
    [grid scrollToItemAtIndexPath:last atScrollPosition:UICollectionViewScrollPositionBottom animated:NO];
    [grid layoutIfNeeded];
    /// All four frames use tab controller coordinates. Record them even on successful runs.
    CGRect row = [grid convertRect:[grid layoutAttributesForItemAtIndexPath:last].frame toView:tabs.view];
    CGRect viewport = [grid convertRect:UIEdgeInsetsInsetRect(grid.bounds, grid.adjustedContentInset) toView:tabs.view];
    CGRect mini = [tabs.mini convertRect:tabs.mini.bounds toView:tabs.view];
    CGRect bar = [tabs.tabBar convertRect:tabs.tabBar.bounds toView:tabs.view];
    NSLog(@"XR mini=%@ tabBar=%@ lastRow=%@ viewport=%@ content=%@ idleInset=%.1f", NSStringFromCGRect(mini), NSStringFromCGRect(bar),
          NSStringFromCGRect(row), NSStringFromCGRect(viewport), NSStringFromCGSize(grid.contentSize), original);
    XCTAssertFalse(tabs.mini.hidden);
    XCTAssertEqualWithAccuracy(CGRectGetWidth(mini), 390, 0.5);
    XCTAssertGreaterThan(CGRectGetHeight(bar), 0);
    XCTAssertLessThanOrEqual(CGRectGetMaxY(mini), CGRectGetMinY(bar));
    XCTAssertLessThanOrEqual(CGRectGetMaxY(viewport), CGRectGetMinY(mini) + 0.5);
    XCTAssertGreaterThan(grid.contentSize.height, CGRectGetHeight(viewport));
    XCTAssertTrue([grid.indexPathsForVisibleItems containsObject:last]);
    XCTAssertTrue(CGRectContainsRect(CGRectInset(viewport, -0.5, -0.5), row));
    for (UIViewController *stack in tabs.viewControllers) {
        XCTAssertGreaterThanOrEqual(stack.additionalSafeAreaInsets.bottom, CGRectGetHeight(mini));
    }
    [player stop];
    [tabs.view layoutIfNeeded];
    [page.view layoutIfNeeded];
    XCTAssertTrue(tabs.mini.hidden);
    XCTAssertEqualWithAccuracy(grid.adjustedContentInset.bottom, original, 0.5);
    for (UIViewController *stack in tabs.viewControllers) XCTAssertEqual(stack.additionalSafeAreaInsets.bottom, 0);
}

/// The same failure reaches each open tab and the detail page. Retrying preserves the choice.
- (void)testFavoriteSaveFailureAndRetrySynchronizeDetailsAndTabs {
    LWCatalogViewController *fixture = [self catalog:@"grid"];
    LWRecoveryUsers *users = [[LWRecoveryUsers alloc] initSingleton];
    users.guest = [[LWOfflineListener alloc] initWithClassName:PFUser.parseClassName];
    users.guest.objectId = @"local";
    users.guest.failure = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:users defaults:nil refresh:^{
        XCTFail(@"Retrying favorites must not refresh the catalog.");
    }];
    UITabBarController *tabs = page.catalogTabs;
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers.firstObject;
    UINavigationController *second = (UINavigationController *)tabs.viewControllers[1];
    LWCatalogViewController *saved = (LWCatalogViewController *)second.viewControllers.firstObject;
    [saved loadViewIfNeeded];
    [page loadViewIfNeeded];
    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    [self activate:(UIButton *)details.actions.arrangedSubviews.lastObject page:details event:UIControlEventTouchUpInside];
    XCTAssertFalse(details.retry.hidden);
    XCTAssertTrue(details.followed);
    XCTAssertFalse(saved.warning.hidden);
    XCTAssertEqualObjects(page.warning.configuration.subtitle, details.retry.configuration.subtitle);
    XCTAssertEqualObjects(saved.rows, @[page.rows.firstObject]);
    [self activate:details.retry page:details event:UIControlEventTouchUpInside];
    XCTAssertFalse(details.retry.hidden);
    XCTAssertFalse(page.warning.hidden);
    users.guest.failure = nil;
    [self activate:saved.warning page:saved event:UIControlEventTouchUpInside];
    XCTAssertTrue(details.retry.hidden);
    XCTAssertTrue(page.warning.hidden);
    XCTAssertTrue(saved.warning.hidden);
    XCTAssertTrue(details.followed);
    XCTAssertTrue([users.guest isSubscribedToChannel:page.rows.firstObject]);
    XCTAssertFalse(saved.favorites.hasPendingChanges);
}

/// The thumb remains available on an offline podcast, including after the last removal.
- (void)testDetailsAndTabsShareFavoritesThroughLastRemoval {
    LWCatalogViewController *page = [self catalog:@"grid"];
    UITabBarController *tabs = page.catalogTabs;
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers[1];
    LWCatalogViewController *saved = (LWCatalogViewController *)stack.viewControllers.firstObject;
    [saved loadViewIfNeeded];
    XCTAssertEqual(saved.favorites, page.favorites);
    XCTAssertEqualObjects(saved.favoriteHeading.accessibilityValue, @"3");
    XCTAssertNil(stack.tabBarItem.badgeValue);
    [page.favorites toggleChannel:[page.catalog loadedChannelWithId:@"bravo"]];
    [page.favorites toggleChannel:[page.catalog loadedChannelWithId:@"golf"]];
    LWChannel *show = [page.catalog loadedChannelWithId:@"foxtrot"];
    XCTAssertEqualObjects(saved.rows, @[show]);
    tabs.selectedIndex = 1;
    NSIndexPath *first = [NSIndexPath indexPathForItem:0 inSection:0];
    [saved.grid.delegate collectionView:saved.grid didSelectItemAtIndexPath:first];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    XCTAssertTrue(details.followed);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    [self activate:(UIButton *)details.actions.arrangedSubviews.lastObject page:details event:UIControlEventTouchUpInside];
    XCTAssertFalse(details.followed);
    XCTAssertTrue(saved.favoriteHeading.hidden);
    XCTAssertEqual(saved.rows.count, 0u);
    XCTAssertEqual(tabs.selectedIndex, 1u);
    XCTAssertTrue(stack.tabBarItem.enabled);
    XCTAssertNotNil(saved.message);
    XCTAssertTrue(details.retry.hidden);
    XCTAssertEqual(stack.topViewController, details);
    show.followerCount = 91;
    [NSNotificationCenter.defaultCenter postNotificationName:LWChannelFollowerCountUpdatedNotification object:nil userInfo:@{kUserInfoChannelIdKey:show.channelId}];
    XCTAssertTrue([details.audience.text containsString:@"91"]);
    XCTAssertFalse(details.followed);
    [self activate:(UIButton *)details.actions.arrangedSubviews.lastObject page:details event:UIControlEventTouchUpInside];
    XCTAssertEqualObjects(saved.rows, @[show]);
    XCTAssertEqualObjects(saved.favoriteHeading.accessibilityValue, @"1");
    XCTAssertTrue(details.followed);
    XCTAssertEqual(show.followerCount, 91);
    LWPodcastCell *cell = LWPodcastCell.new;
    [page toggleSection:LWActivitySectionSilent withMotion:LWViewMotionNone];
    NSIndexPath *position = [page indexPathOfChannel:show];
    [page.grid.delegate collectionView:page.grid willDisplayCell:cell forItemAtIndexPath:position];
    XCTAssertFalse(cell.cover.disc.hidden);
    [page.favorites toggleChannel:show];
    XCTAssertFalse(details.followed);
    [stack popToRootViewControllerAnimated:NO];
    UIStackView *empty = (UIStackView *)saved.message.subviews.firstObject;
    [self activate:(UIButton *)empty.arrangedSubviews.lastObject page:saved event:UIControlEventTouchUpInside];
    XCTAssertEqual(tabs.selectedIndex, 0u);
    XCTAssertEqual(page.rows.count, 8u);
}

/// Holding a podcast offers the reverse of its current state, in the grid and in the list.
- (void)testHoldingAPodcastChangesItsFavorite {
    LWCatalogViewController *page = [self catalog:@"grid"];
    XCTAssertNotNil(page.catalogTabs);
    for (NSUInteger layout = 0; layout < 2; layout++) {
        LWChannel *show = [page.catalog loadedChannelWithId:@"bravo"];
        NSIndexPath *path = [NSIndexPath indexPathForItem:[page.rows indexOfObject:show] inSection:0];
        XCTAssertNotNil([page.grid.delegate collectionView:page.grid contextMenuConfigurationForItemsAtIndexPaths:@[path] point:CGPointZero]);
        XCTAssertNil([page.grid.delegate collectionView:page.grid contextMenuConfigurationForItemsAtIndexPaths:@[] point:CGPointZero]);

        UIMenu *menu = [page menuForChannel:show];
        UIAction *remove = (UIAction *)menu.children.firstObject;
        XCTAssertEqual(menu.children.count, 1u);
        XCTAssertEqualObjects(remove.title, [LWPodcastCover actionTitleForFavorite:YES]);
        [remove performWithSender:nil target:nil];
        XCTAssertFalse([page follows:show]);
        /// A menu that is out of date leaves the newer state alone.
        [remove performWithSender:nil target:nil];
        XCTAssertFalse([page follows:show]);

        UIAction *add = (UIAction *)[page menuForChannel:show].children.firstObject;
        XCTAssertEqualObjects(add.title, [LWPodcastCover actionTitleForFavorite:NO]);
        [add performWithSender:nil target:nil];
        XCTAssertTrue([page follows:show]);
        [page switchLayoutWithMotion:LWViewMotionFade];
    }
}

/// Only a podcast on air can be started from its menu, above the favorite action.
- (void)testHoldingALivePodcastOffersPlayback {
    LWCatalogViewController *page = [self catalog:@"grid"];
    XCTAssertNotNil(page.catalogTabs);
    __block NSString *started = nil;
    page.listenAction = ^UIAction *(LWChannel *channel) {
        return [UIAction actionWithTitle:@"Listen Live" image:nil identifier:nil handler:^(UIAction *action) { started = channel.channelId; }];
    };
    NSUInteger live = 0;
    for (LWChannel *show in page.rows) {
        NSArray<UIMenuElement *> *actions = [page menuForChannel:show].children;
        XCTAssertEqual(actions.count, show.isLive ? 2u : 1u);
        XCTAssertEqualObjects(actions.lastObject.title, [LWPodcastCover actionTitleForFavorite:[page follows:show]]);
        if (!show.isLive || actions.count != 2) continue;
        live++;
        [(UIAction *)actions.firstObject performWithSender:nil target:nil];
        XCTAssertEqualObjects(started, show.channelId);
    }
    XCTAssertGreaterThan(live, 0u);
    XCTAssertLessThan(live, page.rows.count);
}

/**
 Builds one of several registrations of the same podcast.
 @param identifier Server identifier.
 @param name Name whose trailing `Live` the grouping ignores.
 @param state Current state.
 @param followers Decides which registration leads.
 @returns An unsaved object with a stream address that the offline player accepts.
 */
- (PFObject *)registration:(NSString *)identifier name:(NSString *)name state:(NSString *)state followers:(NSInteger)followers {
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: name, LWChannelFieldIsEnabled: @YES, LWChannelFieldState: state, LWChannelFieldListenerCount: @3,
        LWChannelFieldFollowerCount: @(followers), LWChannelFieldStreamUrl: @"https://media.invalid/broadcast"
    }];
    object.objectId = identifier;
    return object;
}

/// One card stands for two registrations. The listener follows the smaller one, which is also the one on air.
- (void)testPodcastWithTwoRegistrationsIsOneCardInTabsDetailsAndPlayer {
    LWCatalogViewController *page = [self catalog:@"grid"];
    LWLivePlayer *player = [self offlinePlayerForPage:page];
    UITabBarController *tabs = [page catalogTabsWithPlayer:player];
    UINavigationController *stack = (UINavigationController *)tabs.viewControllers.firstObject;
    LWCatalogViewController *saved = (LWCatalogViewController *)((UINavigationController *)tabs.viewControllers[1]).viewControllers.firstObject;
    [saved loadViewIfNeeded];
    PFObject *other = [self registration:@"zebra" name:@"Zebra" state:@"offline" followers:50];
    [page.catalog takeFetchedObjects:@[[self registration:@"large" name:@"Bravo" state:@"offline" followers:40],
                                       [self registration:@"bravo" name:@"Bravo Live" state:@"live" followers:12], other] error:nil];
    LWChannel *card = [page.catalog podcastWithId:@"bravo"];
    XCTAssertEqual([page.catalog podcastWithId:@"large"], card);
    XCTAssertEqualObjects(page.rows, (@[card, [page.catalog podcastWithId:@"zebra"]]));
    XCTAssertEqual(card.followerCount, 52);
    XCTAssertTrue([page follows:card]);
    XCTAssertEqualObjects(saved.rows, @[card]);

    /// The held card offers what its registrations offer together.
    NSArray<UIMenuElement *> *actions = [page menuForChannel:card].children;
    XCTAssertEqual(actions.count, 2u);
    XCTAssertEqualObjects(actions.lastObject.title, [LWPodcastCover actionTitleForFavorite:YES]);
    [(UIAction *)actions.firstObject performWithSender:nil target:nil];
    XCTAssertEqualObjects(player.currentChannel.channelId, @"bravo");

    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)stack.topViewController;
    NSString *shown = details.channelID;
    XCTAssertEqualObjects(details.name.text, @"Bravo");
    XCTAssertTrue([details.badge.accessibilityLabel containsString:@"Live"]);
    XCTAssertTrue(details.followed);
    [page.listenAction(card) performWithSender:nil target:nil];
    XCTAssertEqualObjects(player.currentChannel.channelId, @"bravo");
    XCTAssertEqual(player.currentPodcast, card);
    XCTAssertEqualObjects(player.currentPodcast.name, details.name.text);

    /// A listener count names the registration and reaches the open details of its podcast.
    [page.catalog loadedChannelWithId:@"bravo"].listenerCount = 42;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil userInfo:@{kUserInfoChannelIdKey: @"bravo"}];
    XCTAssertTrue([details.audience.text containsString:@"42"]);

    /// Another registration takes the lead. Only the text changes.
    LWAudioStream *stream = player.stream;
    [page.catalog takeFetchedObjects:@[[self registration:@"large" name:@"Bravo" state:@"offline" followers:40],
                                       [self registration:@"bravo" name:@"Bravo Live" state:@"live" followers:60], other] error:nil];
    XCTAssertEqual(stack.topViewController, details);
    XCTAssertEqualObjects(details.channelID, shown);
    XCTAssertEqualObjects(details.name.text, @"Bravo Live");
    XCTAssertEqual(page.rows.firstObject, card);
    XCTAssertEqual(player.stream, stream);
    XCTAssertEqualObjects(player.currentPodcast.name, @"Bravo Live");

    [self activate:(UIButton *)details.actions.arrangedSubviews.lastObject page:details event:UIControlEventTouchUpInside];
    XCTAssertFalse(details.followed);
    XCTAssertEqual(saved.rows.count, 0u);
    [player stop];
}

- (void)testDetailsStayBoundAsShowLeavesTheLiveFilter {
    LWCatalogViewController *page = [self catalog:@"grid"];
    [self selectLive:page];
    page.listenAction = ^UIAction *(LWChannel *channel) {
        return [UIAction actionWithTitle:channel.name image:nil identifier:nil handler:^(UIAction *action) {}];
    };
    UITabBarController *tabs = page.catalogTabs;
    UINavigationController *navigation = (UINavigationController *)tabs.viewControllers.firstObject;
    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)navigation.topViewController;
    XCTAssertEqualObjects(details.channelID, @"bravo");
    XCTAssertTrue([details.badge.accessibilityLabel containsString:@"Live"]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
    XCTAssertEqual(details.links.arrangedSubviews.count, 5u);
    XCTAssertFalse(details.linkPanel.hidden);
    XCTAssertGreaterThan(details.summary.text.length, 800u);
    for (UITextView *field in @[details.name, details.creator, details.summary]) {
        XCTAssertTrue(field.selectable);
        XCTAssertFalse(field.editable);
        XCTAssertFalse(field.scrollEnabled);
    }
    details.summary.selectedRange = NSMakeRange(4, 10);
    LWChannel *channel = page.rows.firstObject;
    channel.listenerCount = 42;
    [NSNotificationCenter.defaultCenter postNotificationName:LWPushNotificationChannelListenerCountUpdated object:nil userInfo:@{kUserInfoChannelIdKey: channel.channelId}];
    XCTAssertTrue([details.audience.text containsString:@"42"]);
    XCTAssertTrue(NSEqualRanges(details.summary.selectedRange, NSMakeRange(4, 10)));
    PFObject *changed = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: @"Bravo", LWChannelFieldState: @"online", LWChannelFieldFollowerCount: @27,
        LWChannelFieldCreator: NSNull.null, LWChannelFieldDescription: NSNull.null, LWChannelFieldChatUrl: @"file:///invalid"
    }];
    changed.objectId = channel.channelId;
    [page.catalog takeFetchedObjects:@[changed] error:nil];
    XCTAssertEqual(page.rows.count, 0u);
    XCTAssertEqual(navigation.topViewController, details);
    XCTAssertTrue([details.badge.accessibilityLabel containsString:@"Online"]);
    XCTAssertTrue([details.audience.text containsString:@"27"]);
    XCTAssertFalse(details.actions.hidden);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    XCTAssertTrue(details.followed);
    XCTAssertTrue(details.creator.hidden);
    XCTAssertTrue(details.summary.hidden);
    /// The show has just ended, so only its day is left in the group.
    XCTAssertTrue(details.links.hidden);
    XCTAssertFalse(details.lastActivity.hidden);
    XCTAssertFalse(details.linkPanel.hidden);
}

@end
#endif
