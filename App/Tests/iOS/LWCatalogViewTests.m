#import <XCTest/XCTest.h>

#if DEBUG
#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "LWPodcastCell.h"
#import "LWPodcastPresentation.h"
#import "LWPodcastCover.h"
#import "LWPodcastDetailsViewController.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"
#import "LWArtworkView.h"
#import "LWArtworkLoader.h"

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
/// Retain a token across cancellation to distinguish cancellation from dictionary removal.
@property (nonatomic, readonly) NSDictionary<NSIndexPath *, id<LWObservedPrefetch>> *prefetches;
@property (nonatomic, readonly) UISegmentedControl *filter;
@property (nonatomic, readonly) UISearchTextField *searchField;
@property (nonatomic, readonly) UILabel *favoriteHeading;
@property (nonatomic, readonly) UIButton *warning;
@property (nonatomic, readonly) LWCatalogMessageView *message;
@property (nonatomic, readonly) NSArray<LWChannel *> *rows;
@end

@interface LWChannelManager (ViewTesting)
- (void)takeFetchedObjects:(NSArray *)objects error:(NSError *)error;
@end

@interface LWPodcastDetailsViewController (ViewTesting)
@property (nonatomic, readonly) UITextView *name;
@property (nonatomic, readonly) UITextView *creator;
@property (nonatomic, readonly) UITextView *summary;
@property (nonatomic, readonly) UIStackView *links;
@property (nonatomic, readonly) UIStackView *actions;
@property (nonatomic, readonly) UIButton *retry;
@property (nonatomic, readonly) UILabel *audience;
@property (nonatomic, readonly) LWPodcastCover *cover;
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
- (void)saveInBackgroundWithBlock:(PFBooleanResultBlock)block {
    block(!self.failure, self.failure);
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
    XCTAssertEqual(page.grid.numberOfSections, 1);
    XCTAssertEqual([page.grid numberOfItemsInSection:0], 8);
    XCTAssertEqualWithAccuracy([page.filter alignmentRectForFrame:page.filter.frame].size.height, 41, 0.5);
    XCTAssertEqualWithAccuracy(page.grid.frame.origin.y, 41, 0.5);
    XCTAssertEqualWithAccuracy(page.filter.frame.size.width, 367, 0.5);
    for (NSInteger i = 0; i < 4; i++) {
        CGRect frame = [page.grid layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]].frame;
        XCTAssertEqualWithAccuracy(frame.origin.x * 3, 36 + (i % 3) * 381, 0.5);
        XCTAssertEqualWithAccuracy(frame.size.width * 3, 345, 0.5);
        XCTAssertEqualWithAccuracy(frame.origin.y * 3, i < 3 ? 78 : 591, 1);
    }
    [self selectLive:page];
    XCTAssertEqualObjects([page.rows valueForKey:@"channelId"], (@[@"bravo", @"charlie", @"echo", @"golf", @"alpha"]));
    XCTAssertTrue([[page.filter titleForSegmentAtIndex:1] containsString:@"(8)"]);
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
    collection.contentOffset = CGPointMake(0, frame.origin.y + 16);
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
    CGRect second = [page.grid convertRect:origins[page.rows[1].channelId].CGRectValue fromView:page.view];
    CGRect third = [page.grid convertRect:origins[page.rows[2].channelId].CGRectValue fromView:page.view];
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
    page.grid.contentOffset = CGPointMake(0, top);
    [page.grid layoutIfNeeded];
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertTrue([page.grid.indexPathsForVisibleItems containsObject:anchor]);
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertEqualWithAccuracy(page.grid.contentOffset.y, top, 0.1);
    LWPodcastCell *row = (LWPodcastCell *)[page.grid cellForItemAtIndexPath:anchor];
    XCTAssertNotNil([self animationOn:row.cover property:@"transform"]);
    [self selectLive:page];
    XCTAssertNil([self animationOn:row.cover property:@"transform"]);
    XCTAssertEqual(page.grid.contentOffset.y, 0);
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
    page.grid.contentOffset = CGPointMake(0, CGRectGetMinY([page.grid layoutAttributesForItemAtIndexPath:anchor].frame));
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
    page.grid.contentOffset = CGPointMake(0, CGRectGetMinY([page.grid layoutAttributesForItemAtIndexPath:second].frame));
    [page.grid layoutIfNeeded];
    [page switchLayoutWithMotion:LWViewMotionMove];
    XCTAssertLessThanOrEqual(page.grid.contentSize.height, CGRectGetHeight(page.grid.bounds));
    XCTAssertEqual(page.grid.contentOffset.y, 0);
    [self moveToEndOfLiveList:podcast onPage:page];
    XCTAssertEqual(page.grid.contentOffset.y, 0);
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
    XCTAssertEqual(page.grid.contentOffset.y, 0);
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
    for (NSUInteger i = 5; i < page.rows.count; i++) {
        [page.grid.delegate collectionView:page.grid willDisplayCell:other forItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]];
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
            XCTAssertEqualWithAccuracy(CGRectGetMinY(cover.disc.frame), -5.08, 0.1);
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
- (void)testLongStatusFitsBesideFavoriteWithTheActualBadgeFont {
    LWChannel *channel = [self catalog:@"grid"].rows[3];
    for (NSNumber *width in @[@108, @109, @115, @122]) {
        CGFloat edge = width.doubleValue;
        LWPodcastCover *cover = [[LWPodcastCover alloc] initWithFrame:CGRectMake(0, 0, edge, edge)];
        [cover showChannel:channel favorite:YES];
        cover.word.text = @"YAYIN SONRASI";
        [cover layoutIfNeeded];
        CGRect marks = CGRectUnion(cover.capsule.frame, cover.disc.frame);
        XCTAssertGreaterThanOrEqual(CGRectGetMinX(marks), 0);
        XCTAssertLessThan(CGRectGetMaxX(marks), edge + 12);
        XCTAssertLessThan(CGRectGetMaxY(marks), edge);
        XCTAssertLessThan(CGRectGetMaxX(cover.capsule.frame), CGRectGetMinX(cover.disc.frame));
        XCTAssertGreaterThanOrEqual(cover.word.font.pointSize, 11);
        CGFloat widthNeeded = [cover.word.text sizeWithAttributes:@{NSFontAttributeName:cover.word.font}].width;
        XCTAssertGreaterThan(widthNeeded, CGRectGetWidth(cover.word.bounds));
        CGSize wrapped = [cover.word sizeThatFits:CGSizeMake(CGRectGetWidth(cover.word.bounds), CGFLOAT_MAX)];
        XCTAssertLessThanOrEqual(wrapped.height, CGRectGetHeight(cover.word.bounds));
        XCTAssertLessThanOrEqual(wrapped.width, CGRectGetWidth(cover.word.bounds));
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
    page.grid.contentOffset = CGPointMake(0, 240);
    [page.grid layoutIfNeeded];
    NSArray *rows = page.rows;
    NSError *offline = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [page.catalog takeFetchedObjects:nil error:offline];
    [page.view layoutIfNeeded];
    XCTAssertEqual(page.rows, rows);
    XCTAssertFalse(page.warning.hidden);
    XCTAssertEqual(page.grid.contentOffset.y, 240);
    [self activate:page.warning page:page event:UIControlEventTouchUpInside];
    [page.view layoutIfNeeded];
    XCTAssertTrue(page.warning.hidden);
    XCTAssertEqual(page.grid.contentOffset.y, 240);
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
    page.grid.contentOffset = CGPointMake(0, 61);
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
    search.grid.contentOffset = CGPointMake(0, 39);
    tabs.selectedIndex = 0;
    XCTAssertEqual(page.filter.selectedSegmentIndex, 0);
    XCTAssertEqual(page.rows.count, 5u);
    XCTAssertEqual(page.grid.contentOffset.y, 61);
    tabs.selectedIndex = 2;
    XCTAssertEqualObjects(search.searchField.text, @"a");
    XCTAssertEqual(search.grid.contentOffset.y, 39);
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
    XCTAssertFalse(details.cover.disc.hidden);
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
    XCTAssertFalse(details.cover.disc.hidden);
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
    XCTAssertFalse(details.cover.disc.hidden);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    [self activate:(UIButton *)details.actions.arrangedSubviews.lastObject page:details event:UIControlEventTouchUpInside];
    XCTAssertTrue(details.cover.disc.hidden);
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
    XCTAssertTrue(details.cover.disc.hidden);
    [self activate:(UIButton *)details.actions.arrangedSubviews.lastObject page:details event:UIControlEventTouchUpInside];
    XCTAssertEqualObjects(saved.rows, @[show]);
    XCTAssertEqualObjects(saved.favoriteHeading.accessibilityValue, @"1");
    XCTAssertFalse(details.cover.disc.hidden);
    XCTAssertEqual(show.followerCount, 91);
    LWPodcastCell *cell = LWPodcastCell.new;
    NSIndexPath *position = [NSIndexPath indexPathForItem:[page.rows indexOfObject:show] inSection:0];
    [page.grid.delegate collectionView:page.grid willDisplayCell:cell forItemAtIndexPath:position];
    XCTAssertFalse(cell.cover.disc.hidden);
    [page.favorites toggleChannel:show];
    XCTAssertTrue(details.cover.disc.hidden);
    [stack popToRootViewControllerAnimated:NO];
    UIStackView *empty = (UIStackView *)saved.message.subviews.firstObject;
    [self activate:(UIButton *)empty.arrangedSubviews.lastObject page:saved event:UIControlEventTouchUpInside];
    XCTAssertEqual(tabs.selectedIndex, 0u);
    XCTAssertEqual(page.rows.count, 8u);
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
    XCTAssertTrue([details.cover.marks containsString:@"Live"]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 2u);
    XCTAssertEqual(details.links.arrangedSubviews.count, 5u);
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
    XCTAssertTrue([details.cover.marks containsString:@"Online"]);
    XCTAssertTrue([details.audience.text containsString:@"27"]);
    XCTAssertFalse(details.actions.hidden);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
    XCTAssertFalse(details.cover.disc.hidden);
    XCTAssertTrue(details.creator.hidden);
    XCTAssertTrue(details.summary.hidden);
    XCTAssertTrue(details.links.hidden);
}

@end
#endif
