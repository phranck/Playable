#import <XCTest/XCTest.h>

#if DEBUG && TARGET_OS_SIMULATOR
#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "LWPodcastCell.h"
#import "LWPodcastCover.h"
#import "LWPodcastDetailsViewController.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWUserManager.h"
#import "LWArtworkView.h"

/// Exercise real views in the hostless test bundle, with no window, network or persisted state.
@interface LWCatalogViewController (ViewTesting)
+ (instancetype)previewForMode:(NSString *)mode;
@property (nonatomic, readonly) LWChannelManager *catalog;
@property (nonatomic, readonly) LWUserManager *users;
@property (nonatomic, readonly) UICollectionView *grid;
@property (nonatomic, readonly) UISegmentedControl *filter;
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
@property (nonatomic, readonly) UILabel *audience;
@property (nonatomic, readonly) LWPodcastCover *cover;
@end

@interface LWPodcastCover (ViewTesting)
@property (nonatomic, readonly) UIView *disc;
@property (nonatomic, readonly) UIView *capsule;
@property (nonatomic, readonly) UILabel *word;
@property (nonatomic, readonly) LWArtworkView *artwork;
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
@end

@implementation LWDeferredArtwork
- (NSURLSessionDataTask *)requestImageAtURL:(NSURL *)url completion:(void (^)(UIImage *))completion {
    self.requested = url;
    self.reply = completion;
    return nil;
}
@end

@interface LWUserManager (ViewTesting)
- (instancetype)initSingleton;
@end

/// Keep recovery pending until the test supplies a failure or a refreshed list.
@interface LWRecoveryUsers : LWUserManager
@property (nonatomic, strong) NSError *failure;
@property (nonatomic) BOOL pending;
@property (nonatomic) NSInteger attempts;
@end

@implementation LWRecoveryUsers
- (NSError *)sessionRecoveryError { return self.failure; }
- (BOOL)isRecoveringSession { return self.pending; }
- (PFUser *)currentUser { return nil; }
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
- (void)activate:(UIControl *)control page:(LWCatalogViewController *)page event:(UIControlEvents)event {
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

- (void)testTwoColumnsAndSharedOrderWithAnOddLiveCount {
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
        XCTAssertEqualWithAccuracy(frame.origin.x * 3, i % 2 ? 616 : 34, 1);
        XCTAssertEqualWithAccuracy(frame.size.width * 3, 529, 0.5);
        XCTAssertEqualWithAccuracy(frame.origin.y * 3, i < 2 ? 78 : 774, 2);
    }
    [self selectLive:page];
    XCTAssertEqualObjects([page.rows valueForKey:@"channelId"], (@[@"bravo", @"charlie", @"echo", @"golf", @"alpha"]));
    XCTAssertTrue([[page.filter titleForSegmentAtIndex:1] containsString:@"(8)"]);
}

- (void)testAllMarksAndReuseInBothAppearances {
    LWCatalogViewController *page = [self catalog:@"grid"];
    LWPodcastCover *cover = [[LWPodcastCover alloc] initWithFrame:CGRectMake(0, 0, 176, 176)];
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
            XCTAssertEqualWithAccuracy(CGRectGetMaxX(cover.disc.frame), 182.77, 0.1);
            XCTAssertEqualWithAccuracy(CGRectGetMinY(cover.disc.frame), -6.77, 0.1);
            if (!cover.capsule.hidden) {
                XCTAssertLessThan(CGRectGetMaxX(cover.capsule.frame), CGRectGetMinX(cover.disc.frame));
                XCTAssertEqualWithAccuracy(CGColorGetAlpha(cover.word.layer.borderColor), style.integerValue == UIUserInterfaceStyleDark ? 1 : 0.4, 0.01);
            }
        }
        [cover showChannel:nil favorite:NO];
        XCTAssertEqualObjects(cover.marks, @"");
        XCTAssertNotNil(cover.artwork.image);
        XCTAssertEqual(cover.artwork.contentMode, UIViewContentModeCenter);
    }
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
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:fixture.users refresh:^{}];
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
    LWCatalogViewController *page = [[LWCatalogViewController alloc] initWithCatalog:fixture.catalog userManager:users refresh:^{ refreshes++; }];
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

- (void)testFailedRefreshKeepsPositionAndRetryClearsWarning {
    LWCatalogViewController *page = [self catalog:@"grid"];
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

- (void)testDetailsStayBoundAsShowLeavesTheLiveFilter {
    LWCatalogViewController *page = [self catalog:@"grid"];
    [self selectLive:page];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
    page.listenAction = ^UIAction *(LWChannel *channel) {
        return [UIAction actionWithTitle:channel.name image:nil identifier:nil handler:^(UIAction *action) {}];
    };
    [page.grid.delegate collectionView:page.grid didSelectItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]];
    LWPodcastDetailsViewController *details = (LWPodcastDetailsViewController *)navigation.topViewController;
    XCTAssertEqualObjects(details.channelID, @"bravo");
    XCTAssertTrue([details.cover.marks containsString:@"Live"]);
    XCTAssertEqual(details.actions.arrangedSubviews.count, 1u);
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
    XCTAssertTrue(details.actions.hidden);
    XCTAssertTrue(details.creator.hidden);
    XCTAssertTrue(details.summary.hidden);
    XCTAssertTrue(details.links.hidden);
}

@end
#endif
