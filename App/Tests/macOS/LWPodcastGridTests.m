//
//  LWPodcastGridTests.m
//  One podcast with several registrations stands in the Mac grid once and answers to each of them.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>

#import "LWPrivateInterfaces.h"
#import "LWActivitySections.h"
#import "LWApplicationViewController.h"
#import "LWChannel.h"
#import "LWChannel+PodcastText.h"
#import "LWChannelGridContent.h"
#import "LWChannelGridFlowLayout.h"
#import "LWChannelGridItemControlView.h"
#import "LWChannelGridItemDetailView.h"
#import "LWChannelGridSectionHeaderView.h"
#import "LWChannelGridViewController.h"
#import "LWLiveAnnouncer.h"
#import "LWPlayerPlayPauseButton.h"
#import "NSDictionary+Playable.h"
#import "NSString+Playable.h"
#import "PFUser+Playable.h"

/// `LWChannelManager.m`
@interface LWChannelManager (PodcastGridTesting)
- (void)fetchChannels:(PFQueryArrayResultBlock)completion;
- (void)takeCorrections:(nullable id)corrections;
@end

/// Parse's own initializer, which builds a user without the SDK being set up.
@interface PFUser (PodcastGridTesting)
- (instancetype)initWithClassName:(NSString *)name;
@end

/// Registers the real grid observers without loading a view.
@interface LWChannelGridViewController (PodcastGridTesting)
- (void)setupNotifications;
- (LWChannelGridContent *)currentContent;
- (void)toggleSection:(NSInteger)section;
- (void)showCurrentContent;
@property (nonatomic, strong) LWChannelGridContent *content;
@property (nonatomic, readonly) NSCollectionView *collectionView;
@property (nonatomic, readonly, getter=isShowingAChange) BOOL showingAChange;
@end

/// `LWApplicationViewController.m`
@interface LWApplicationViewController (PodcastGridTesting)
- (void)setupNotifications;
- (NSArray<NSString *> *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar;
- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)inserted;
- (void)selectSortOrder:(NSMenuItem *)sender;
- (BOOL)validateMenuItem:(NSMenuItem *)menuItem;
@property (nonatomic, strong) LWChannelGridViewController *gridViewController;
@end

/// `NSApplication+MainMenu.m`
@interface NSApplication (PodcastGridTesting)
- (NSMenuItem *)_viewSubmenu;
@end

/// `LWChannelGridSectionHeaderView.m`
@interface LWChannelGridSectionHeaderView (PodcastGridTesting)
@property (nonatomic, readonly) NSTextField *titleTextField;
@property (nonatomic, readonly) NSTextField *periodTextField;
@property (nonatomic, readonly) NSTextField *countTextField;
@property (nonatomic, readonly) NSImageView *chevronView;
@property (nonatomic, readonly) NSButton *toggleButton;
@end

/// `LWChannelGridItemDetailView.m`
@interface LWChannelGridItemDetailView (PodcastGridTesting)
@property (nonatomic, readonly) NSTextField *lastActivity;
@property (nonatomic, readonly) NSImageView *lastActivityIcon;
@property (nonatomic, readonly) NSTextField *channelDescriptionLabel;
@property (nonatomic, readonly) NSButton *websiteButton;
@end

/// `LWLiveAnnouncer.m`
@interface LWLiveAnnouncer (PodcastGridTesting)
- (instancetype)initPrivate;
- (BOOL)shouldAnnounceChannelId:(NSString *)channelId inState:(LWChannelState)state;
@end

/// `LWChannelGridItemControlView.m`
@interface LWChannelGridItemControlView (PodcastGridTesting)
@property (nonatomic, readonly) LWPlayerPlayPauseButton *playPauseButton;
@end

/**
 The grid, its items and the announcements, with registrations that form one podcast.

 The manager is the shared one, because the grid reads no other. What it held is put back after each
 test, and neither a catalog request nor the signed-in user is reached.
 */
@interface LWPodcastGridTests : XCTestCase
@property (nonatomic, strong) LWChannelManager *manager;
@property (nonatomic, strong) PFUser *user;
@end

@implementation LWPodcastGridTests

- (void)setUp {
    [super setUp];
    self.manager = LWChannelManager.sharedManager;
    self.user = [[PFUser alloc] initWithClassName:PFUser.parseClassName];

    PFUser *user = self.user;
    [self replaceMethod:class_getClassMethod(PFUser.class, @selector(currentUser)) withBlock:^PFUser *(id receiver) { return user; }];
    [self replaceMethod:class_getInstanceMethod(LWChannelManager.class, @selector(fetchChannels:))
              withBlock:^(id receiver, PFQueryArrayResultBlock completion) {}];

    NSArray *live = [self.manager valueForKey:@"liveChannels"], *offline = [self.manager valueForKey:@"offlineChannels"];
    LWChannelFilterCriteria criteria = self.manager.channelFilterCriteria;
    NSString *term = self.manager.searchTerm;
    LWChannelManager *manager = self.manager;
    [self addTeardownBlock:^{
        [manager takeCorrections:nil];
        [manager setValue:live forKey:@"liveChannels"];
        [manager setValue:offline forKey:@"offlineChannels"];
        manager.channelFilterCriteria = criteria;
        manager.searchTerm = term;
    }];
}

// MARK: - Helpers

/// Puts a block in place of a method until the test ends.
- (void)replaceMethod:(Method)method withBlock:(id)block {
    IMP original = method_setImplementation(method, imp_implementationWithBlock(block));
    [self addTeardownBlock:^{ imp_removeBlock(method_setImplementation(method, original)); }];
}

/// A registration as a fetch hands it over.
- (PFObject *)registration:(NSString *)identifier name:(NSString *)name state:(NSString *)state followers:(NSInteger)followers {
    PFObject *object = [PFObject objectWithClassName:kLWChannelClassName dictionary:@{
        LWChannelFieldName: name,
        LWChannelFieldState: state,
        LWChannelFieldFollowerCount: @(followers),
        LWChannelFieldListenerCount: @0,
        LWChannelFieldIsEnabled: @YES,
    }];
    object.objectId = identifier;
    return object;
}

/// "Evening Talk" registered twice, led by the first and in the given states, and one other podcast.
- (LWChannel *)loadTalkInState:(NSString *)first andState:(NSString *)second {
    [self.manager takeFetchedObjects:@[ [self registration:@"grid-a" name:@"Evening Talk" state:first followers:20],
                                        [self registration:@"grid-b" name:@"Evening Talk Live" state:second followers:5],
                                        [self registration:@"grid-c" name:@"Other" state:@"offline" followers:1] ] error:nil];
    return [self.manager podcastWithId:@"grid-a"];
}

/// A grid that shows what the manager holds, with every section expanded.
- (LWChannelGridViewController *)grid {
    LWChannelGridViewController *grid = LWChannelGridViewController.new;
    [grid setupNotifications];
    [grid setValue:NSIndexSet.indexSet forKey:@"collapsedSections"];
    grid.content = grid.currentContent;
    return grid;
}

/// Waits for the grid to hold these podcasts off air, in this order.
- (void)waitForGrid:(LWChannelGridViewController *)grid toShow:(NSArray<NSString *> *)identifiers {
    NSPredicate *shown = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) {
        NSMutableArray *offline = NSMutableArray.new;
        for (NSInteger section = 1; section < LWActivitySectionCount; section++) {
            [offline addObjectsFromArray:[grid.content.channels[@(section)] valueForKey:@"channelId"]];
        }
        return [offline isEqual:identifiers];
    }];
    [self waitForExpectations:@[ [self expectationForPredicate:shown evaluatedWithObject:grid handler:nil] ] timeout:3];
}

// MARK: - Grid

- (void)testEachRegistrationLeadsToTheSamePlaceInTheGrid {
    LWChannel *card = [self loadTalkInState:@"offline" andState:@"live"];
    LWChannelGridViewController *grid = self.grid;

    XCTAssertEqualObjects(grid.content.channels[@(LWActivitySectionOnAir)], @[ card ]);
    XCTAssertEqualObjects([grid.content.channels[@(LWActivitySectionSilent)] valueForKey:@"channelId"], @[ @"grid-c" ]);

    NSDictionary *channels = self.manager.channelsForCurrentFilterCriteria;
    NSIndexPath *place = [NSIndexPath indexPathForItem:0 inSection:LWChannelSectionLive];
    XCTAssertEqualObjects([channels indexPathForChannelWithId:@"grid-a"], place);
    XCTAssertEqualObjects([channels indexPathForChannelWithId:@"grid-b"], place);
    XCTAssertNil([channels indexPathForChannelWithId:@"grid-missing"]);
}

/// A follow stored before the registrations were combined can name the smaller one.
- (void)testTheFollowedFilterFindsAPodcastThroughAnyRegistration {
    [self loadTalkInState:@"offline" andState:@"offline"];
    LWChannelGridViewController *grid = self.grid;
    self.user[kChannelsKeyPath] = @[ @"grid-b" ];

    self.manager.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;

    [self waitForGrid:grid toShow:@[ @"grid-a" ]];
    XCTAssertTrue([self.user isSubscribedToChannel:grid.content.channels[@(LWChannelSectionOffline)].firstObject]);
}

/// The corrections can arrive after the grid is on screen.
- (void)testTheGridFollowsCorrectionsThatArriveLater {
    [self loadTalkInState:@"offline" andState:@"offline"];
    LWChannelGridViewController *grid = self.grid;
    XCTAssertEqual([grid.content countInSection:LWActivitySectionSilent], 2u);

    [self.manager takeCorrections:@{ @"split": @[ @"grid-b" ] }];
    [self waitForGrid:grid toShow:@[ @"grid-a", @"grid-b", @"grid-c" ]];

    [self.manager takeCorrections:@{ @"merge": @[ @[ @"grid-a", @"grid-b", @"grid-c" ] ] }];
    [self waitForGrid:grid toShow:@[ @"grid-a" ]];
}

// MARK: - Sections by Activity

/// A podcast last active this many days ago, or never where the number is negative.
- (PFObject *)podcast:(NSString *)name state:(NSString *)state days:(NSInteger)days {
    PFObject *object = [self registration:name name:name state:state followers:1];
    if (days >= 0) object[LWChannelFieldLastActivityAt] = [NSDate dateWithTimeIntervalSinceNow:-86400.0 * days];
    return object;
}

/// The real grid in a window that is never ordered in, so every batch update reaches AppKit unseen.
- (LWChannelGridViewController *)gridInWindowWithPodcasts:(NSArray<PFObject *> *)podcasts defaults:(NSUserDefaults *)defaults {
    self.manager.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
    [self.manager takeFetchedObjects:podcasts error:nil];
    LWChannelGridViewController *grid = LWChannelGridViewController.new;
    grid.defaults = defaults;
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 900, 1400) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
    window.releasedWhenClosed = NO;
    window.contentViewController = grid;
    [window setContentSize:NSMakeSize(900, 1400)];
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self.manager];
    [window layoutIfNeeded];
    [self addTeardownBlock:^{ [window close]; }];
    return grid;
}

/// Lets the main run loop turn until this holds. A predicate expectation looks once a second, longer than most movements take.
- (BOOL)waitUntil:(BOOL (^)(void))condition {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!condition() && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.mainRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    return condition();
}

/// Waits until nothing moves and compares what AppKit counts with what the grid should show.
- (void)waitForGrid:(LWChannelGridViewController *)grid toCount:(NSArray<NSNumber *> *)counts {
    BOOL settled = [self waitUntil:^BOOL {
        if (grid.isShowingAChange) return NO;
        for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
            if ([grid.collectionView numberOfItemsInSection:section] != counts[section].integerValue) return NO;
        }
        return YES;
    }];
    XCTAssertTrue(settled, @"%@", counts);
    XCTAssertEqual(grid.collectionView.numberOfSections, LWActivitySectionCount);
}

- (LWChannelGridSectionHeaderView *)headerOfSection:(NSInteger)section inGrid:(LWChannelGridViewController *)grid {
    [grid.view.window layoutIfNeeded];
    return (LWChannelGridSectionHeaderView *)[grid.collectionView supplementaryViewForElementKind:NSCollectionElementKindSectionHeader
                                                                                      atIndexPath:[NSIndexPath indexPathForItem:0 inSection:section]];
}

- (NSUserDefaults *)detachedDefaults {
    NSString *suite = NSUUID.UUID.UUIDString;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    return defaults;
}

- (void)testTheLastSectionExpandsAndCollapsesAndIsRemembered {
    NSUserDefaults *defaults = self.detachedDefaults;
    NSArray *podcasts = @[ [self podcast:@"r" state:@"offline" days:1], [self podcast:@"s1" state:@"offline" days:-1], [self podcast:@"s2" state:@"offline" days:800] ];
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:podcasts defaults:defaults];
    [self waitForGrid:grid toCount:@[ @0, @1, @0, @0 ]];

    LWChannelGridSectionHeaderView *header = [self headerOfSection:LWActivitySectionSilent inGrid:grid];
    XCTAssertEqualObjects(header.countTextField.stringValue, @"2");
    XCTAssertFalse(header.toggleButton.hidden);
    XCTAssertEqualObjects(header.toggleButton.accessibilityValue, NSLocalizedString(@"Collapsed", nil));
    XCTAssertTrue([self headerOfSection:LWActivitySectionRecent inGrid:grid].toggleButton.hidden);
    XCTAssertEqual([self headerOfSection:LWActivitySectionEarlier inGrid:grid].frame.size.height, 0);

    [header.toggleButton performClick:nil];
    [self waitForGrid:grid toCount:@[ @0, @1, @0, @2 ]];
    XCTAssertEqual([LWActivitySections collapsedSectionsInDefaults:defaults].count, 0u);
    XCTAssertEqualObjects([self headerOfSection:LWActivitySectionSilent inGrid:grid].toggleButton.accessibilityValue, NSLocalizedString(@"Expanded", nil));

    // A detail panel in the section closes with it.
    NSIndexPath *open = [NSIndexPath indexPathForItem:1 inSection:LWActivitySectionSilent];
    LWChannelGridFlowLayout *layout = (LWChannelGridFlowLayout *)grid.collectionView.collectionViewLayout;
    [layout expandDetailViewAtIndexPath:open completion:nil];
    [grid toggleSection:LWActivitySectionSilent];
    [self waitForGrid:grid toCount:@[ @0, @1, @0, @0 ]];
    XCTAssertNil(layout.selectedIndexPath);

    LWChannelGridViewController *next = LWChannelGridViewController.new;
    next.defaults = defaults;
    XCTAssertEqual(next.currentContent.channels[@(LWActivitySectionSilent)].count, 0u);
    [grid toggleSection:LWActivitySectionSilent];
    next.defaults = defaults;
    XCTAssertEqual(next.currentContent.channels[@(LWActivitySectionSilent)].count, 2u);
}

/// The last entry beside the link icons. A full description still fits into the fixed height, with links and without.
- (void)testTheDetailPanelNamesTheLastActivityWithinItsHeight {
    LWChannelGridItemDetailView *panel = [[LWChannelGridItemDetailView alloc] initWithFrame:NSMakeRect(0, 0, 660, kDetailViewExpandedHeight)];
    // The panel holds its podcast weakly.
    NSMutableArray *shown = NSMutableArray.new;
    void (^show)(NSString *, NSString *) = ^(NSString *state, NSString *website) {
        PFObject *object = [self podcast:@"p" state:state days:90];
        object[LWChannelFieldCreator] = @"Somebody";
        object[LWChannelFieldDescription] = [@"" stringByPaddingToLength:1500 withString:@"Many words about this podcast. " startingAtIndex:0];
        if (website) object[LWChannelFieldWebsiteUrl] = website;
        [shown addObject:[[LWChannel alloc] initWithObject:object]];
        panel.channel = shown.lastObject;
        [panel layoutSubtreeIfNeeded];
    };
    for (NSString *website in @[ @"https://example.com", @"" ]) {
        show(@"offline", website.length ? website : nil);
        NSString *day = [shown.lastObject lastActivityDayWithLocale:NSLocale.currentLocale];
        XCTAssertEqualObjects(panel.lastActivity.stringValue, ([NSString stringWithFormat:NSLocalizedString(@"Last activity: %@", nil), day]));
        NSRect icon = panel.lastActivityIcon.frame, activity = panel.lastActivity.frame, text = panel.channelDescriptionLabel.frame;
        if (website.length) XCTAssertEqual(NSMinX(icon), NSMaxX(panel.websiteButton.frame) + 20);
        else XCTAssertEqual(NSMinX(icon), NSMinX(text));
        XCTAssertLessThanOrEqual(NSMaxX(icon), NSMinX(activity));
        XCTAssertGreaterThanOrEqual(NSWidth(activity), panel.lastActivity.intrinsicContentSize.width - 1);
        XCTAssertLessThanOrEqual(NSMaxX(activity), NSWidth(panel.container.frame));
        XCTAssertGreaterThanOrEqual(NSMinY(text), NSMaxY(icon));
        XCTAssertGreaterThanOrEqual(NSHeight(text), 7 * 16);
        XCTAssertFalse(panel.hasAmbiguousLayout);
    }
    show(@"live", nil);
    XCTAssertNil(panel.lastActivity);
    XCTAssertNil(panel.lastActivityIcon);
    XCTAssertNil(panel.shownActivityDay);
}

/// A later date can arrive without the podcast changing places.
- (void)testAnOpenPanelFollowsTheLastActivity {
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:@[ [self podcast:@"r" state:@"offline" days:9] ] defaults:nil];
    LWChannelGridFlowLayout *layout = (LWChannelGridFlowLayout *)grid.collectionView.collectionViewLayout;
    NSIndexPath *open = [NSIndexPath indexPathForItem:0 inSection:LWActivitySectionRecent];
    [layout expandDetailViewAtIndexPath:open completion:nil];
    LWChannelGridItemDetailView *(^panel)(void) = ^{
        [grid.view.window layoutIfNeeded];
        return (LWChannelGridItemDetailView *)[grid.collectionView supplementaryViewForElementKind:LWCollectionElementKindItemDetail atIndexPath:open];
    };
    NSString *before = panel().shownActivityDay;
    XCTAssertNotNil(before);
    [self.manager takeFetchedObjects:@[ [self podcast:@"r" state:@"offline" days:0] ] error:nil];
    [grid showCurrentContent];
    XCTAssertEqualObjects(panel().shownActivityDay, [[self.manager podcastWithId:@"r"] lastActivityDayWithLocale:NSLocale.currentLocale]);
    XCTAssertNotEqualObjects(panel().shownActivityDay, before);
}

/// A click during a movement is worked out once that has ended, and two clicks leave everything as it was.
- (void)testCollapsingDuringAMovementWaitsForIt {
    NSArray *podcasts = @[ [self podcast:@"r" state:@"offline" days:1], [self podcast:@"s" state:@"offline" days:-1] ];
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:podcasts defaults:nil];
    [grid toggleSection:LWActivitySectionSilent];
    XCTAssertTrue(grid.isShowingAChange);
    [grid toggleSection:LWActivitySectionSilent];
    [self waitForGrid:grid toCount:@[ @0, @1, @0, @0 ]];
}

/// The podcast has no place while it is collapsed, and it returns to another section than it came from.
- (void)testAPodcastMovesOutOfTheCollapsedSectionAndBack {
    NSArray *(^catalog)(NSString *) = ^(NSString *state) {
        return @[ [self podcast:@"s1" state:state days:800], [self podcast:@"s2" state:@"offline" days:-1] ];
    };
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:catalog(@"offline") defaults:nil];
    [self waitForGrid:grid toCount:@[ @0, @0, @0, @0 ]];

    [self.manager takeFetchedObjects:catalog(@"live") error:nil];
    [grid showCurrentContent];
    [self waitForGrid:grid toCount:@[ @1, @0, @0, @0 ]];
    XCTAssertEqualObjects([self headerOfSection:LWActivitySectionSilent inGrid:grid].countTextField.stringValue, @"1");

    [self.manager takeFetchedObjects:catalog(@"offline") error:nil];
    [grid showCurrentContent];
    [self waitForGrid:grid toCount:@[ @0, @1, @0, @0 ]];

    // Only the number behind the collapsed heading changes.
    [self.manager takeFetchedObjects:[catalog(@"offline") arrayByAddingObject:[self podcast:@"s3" state:@"offline" days:-1]] error:nil];
    [grid showCurrentContent];
    [self waitForGrid:grid toCount:@[ @0, @1, @0, @0 ]];
    XCTAssertEqualObjects([self headerOfSection:LWActivitySectionSilent inGrid:grid].countTextField.stringValue, @"2");
}

/// Shows start and end behind every combination of collapsed headings, and the full counts stay right.
- (void)testShowsStartAndEndWhilstSectionsAreCollapsed {
    NSArray *(^catalog)(NSArray<NSString *> *) = ^(NSArray<NSString *> *live) {
        NSMutableArray *podcasts = NSMutableArray.new;
        [@{ @"r": @1, @"e1": @90, @"e2": @91, @"s": @800 } enumerateKeysAndObjectsUsingBlock:^(NSString *name, NSNumber *days, BOOL *stop) {
            [podcasts addObject:[self podcast:name state:([live containsObject:name] ? @"live" : @"offline") days:days.integerValue]];
        }];
        return podcasts;
    };
    // Bits name the collapsed ones among On Air Now, A While Ago and the last section.
    NSArray *collapsible = @[ @(LWActivitySectionOnAir), @(LWActivitySectionEarlier), @(LWActivitySectionSilent) ];
    for (NSUInteger bits = 0; bits < 8; bits++) {
        NSMutableIndexSet *collapsed = NSMutableIndexSet.new;
        for (NSUInteger bit = 0; bit < 3; bit++) {
            if (bits & (1 << bit)) [collapsed addIndex:[collapsible[bit] unsignedIntegerValue]];
        }
        LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:catalog(@[]) defaults:nil];
        [grid setValue:collapsed forKey:@"collapsedSections"];
        [grid showCurrentContent];
        void (^expect)(NSArray<NSNumber *> *) = ^(NSArray<NSNumber *> *counts) {
            NSMutableArray *shown = NSMutableArray.new;
            for (NSUInteger section = 0; section < counts.count; section++) [shown addObject:([collapsed containsIndex:section] ? @0 : counts[section])];
            [self waitForGrid:grid toCount:shown];
            for (NSUInteger section = 0; section < counts.count; section++) {
                XCTAssertEqual([grid.content countInSection:section], counts[section].unsignedIntegerValue, @"%lu, section %lu", bits, section);
                if (counts[section].integerValue == 0) continue;
                // AppKit brings a heading in with the movement around it.
                XCTAssertTrue([self waitUntil:^BOOL {
                    LWChannelGridSectionHeaderView *header = [self headerOfSection:section inGrid:grid];
                    return [header.countTextField.stringValue isEqualToString:counts[section].stringValue] && NSHeight(header.frame) > 0;
                }], @"%lu, section %lu", bits, section);
            }
        };
        expect(@[ @0, @1, @2, @1 ]);
        // The first show starts, others join it, and all end again, the last one alone.
        NSArray *steps = @[ @[ @[ @"e1" ], @[ @1, @1, @1, @1 ] ], @[ @[ @"e1", @"s", @"r" ], @[ @3, @0, @1, @0 ] ],
                            @[ @[ @"s" ], @[ @1, @2, @1, @0 ] ], @[ @[], @[ @0, @3, @1, @0 ] ] ];
        for (NSArray *step in steps) {
            [self.manager takeFetchedObjects:catalog(step[0]) error:nil];
            [grid showCurrentContent];
            expect(step[1]);
        }
        // The grid still listens to the shared manager, and the next one starts from an empty catalog.
        [NSNotificationCenter.defaultCenter removeObserver:grid];
        [self.manager takeFetchedObjects:@[] error:nil];
    }
}

/// A panel closes with its own section and with one above it, whose rows carry it along, and stays open otherwise.
- (void)testAPanelClosesOnlyWhereItsRowLeavesOrMoves {
    NSArray *podcasts = @[ [self podcast:@"l" state:@"live" days:0], [self podcast:@"r" state:@"offline" days:1], [self podcast:@"e" state:@"offline" days:90] ];
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:podcasts defaults:nil];
    LWChannelGridFlowLayout *layout = (LWChannelGridFlowLayout *)grid.collectionView.collectionViewLayout;
    NSMutableArray *counts = [@[ @1, @1, @1, @0 ] mutableCopy];
    [self waitForGrid:grid toCount:counts];
    for (NSArray<NSNumber *> *pair in @[ @[ @0, @0 ], @[ @2, @2 ], @[ @1, @2 ], @[ @1, @0 ] ]) {
        NSInteger section = pair[1].integerValue;
        NSIndexPath *open = [NSIndexPath indexPathForItem:0 inSection:pair[0].integerValue];
        [layout expandDetailViewAtIndexPath:open completion:nil];
        [grid toggleSection:section];
        counts[section] = @(1 - [counts[section] integerValue]);
        [self waitForGrid:grid toCount:counts];
        if (open.section < section) XCTAssertEqualObjects(layout.selectedIndexPath, open);
        else XCTAssertNil(layout.selectedIndexPath);
    }
}

/// The heading fits the smallest window in both languages and speaks its title, period and number.
- (void)testHeadingsNameTheirPeriod {
    NSArray *podcasts = @[ [self podcast:@"l" state:@"live" days:0], [self podcast:@"r" state:@"offline" days:1],
                           [self podcast:@"e" state:@"offline" days:90], [self podcast:@"s" state:@"offline" days:-1] ];
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:podcasts defaults:nil];
    [self waitForGrid:grid toCount:@[ @1, @1, @1, @0 ]];
    NSArray *periods = @[ @"", NSLocalizedString(@"last 30 days", nil), NSLocalizedString(@"30 days to 1 year", nil), @"" ];
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        LWChannelGridSectionHeaderView *header = [self headerOfSection:section inGrid:grid];
        [header layoutSubtreeIfNeeded];
        XCTAssertEqualObjects(header.periodTextField.stringValue, [periods[section] uppercaseString]);
        XCTAssertEqual(header.toggleButton.hidden, section == LWActivitySectionRecent);
        XCTAssertEqual(header.periodTextField.isAccessibilityElement, section == LWActivitySectionRecent);
        XCTAssertTrue([header.toggleButton.accessibilityLabel containsString:periods[section]] || [periods[section] length] == 0);
        XCTAssertGreaterThan(NSMinX(header.countTextField.frame), NSMaxX(header.titleTextField.frame));
        XCTAssertFalse(header.hasAmbiguousLayout);
    }
    for (NSString *language in @[ @"de", @"en" ]) {
        NSBundle *strings = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:language ofType:@"lproj"]];
        for (NSString *key in @[ @"last 30 days", @"30 days to 1 year" ]) XCTAssertNotNil([strings localizedStringForKey:key value:nil table:nil]);
        LWChannelGridSectionHeaderView *header = [self headerOfSection:LWActivitySectionEarlier inGrid:grid];
        for (NSArray<NSString *> *pair in @[ @[ @"Recently on Air", @"last 30 days" ], @[ @"A While Ago", @"30 days to 1 year" ] ]) {
            header.titleTextField.stringValue = [strings localizedStringForKey:pair[0] value:nil table:nil].uppercaseString;
            header.periodTextField.stringValue = [strings localizedStringForKey:pair[1] value:nil table:nil].uppercaseString;
            header.countTextField.stringValue = @"1234";
            [header layoutSubtreeIfNeeded];
            XCTAssertLessThan(NSMaxX(header.chevronView.frame), LWGridWindowWidthForColumns(4), @"%@ %@", language, pair[0]);
        }
    }
}

- (void)testFavoritesAndSearchKeepTheNumberOfSections {
    self.user[kChannelsKeyPath] = @[ @"silent one", @"live" ];
    NSArray *podcasts = @[ [self podcast:@"live" state:@"live" days:0], [self podcast:@"recent" state:@"offline" days:1],
                           [self podcast:@"earlier" state:@"offline" days:90], [self podcast:@"silent one" state:@"offline" days:-1],
                           [self podcast:@"silent two" state:@"offline" days:-1] ];
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:podcasts defaults:nil];
    [self waitForGrid:grid toCount:@[ @1, @1, @1, @0 ]];

    self.manager.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    [self waitForGrid:grid toCount:@[ @1, @1, @0, @0 ]];
    for (NSInteger section = 0; section < 2; section++) {
        XCTAssertTrue([self headerOfSection:section inGrid:grid].toggleButton.hidden);
        XCTAssertEqualObjects([self headerOfSection:section inGrid:grid].periodTextField.stringValue, @"");
    }
    self.manager.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
    [self waitForGrid:grid toCount:@[ @1, @1, @1, @0 ]];

    self.manager.searchTerm = @"silent";
    [self waitForGrid:grid toCount:@[ @0, @0, @0, @2 ]];
    XCTAssertTrue([self waitUntil:^BOOL { return [self headerOfSection:LWActivitySectionSilent inGrid:grid].toggleButton.hidden; }]);
    self.manager.searchTerm = nil;
    [self waitForGrid:grid toCount:@[ @1, @1, @1, @0 ]];

    // A collapsed live section hides nothing from a search or from the favorites.
    [grid toggleSection:LWActivitySectionOnAir];
    [self waitForGrid:grid toCount:@[ @0, @1, @1, @0 ]];
    self.manager.searchTerm = @"live";
    [self waitForGrid:grid toCount:@[ @1, @0, @0, @0 ]];
    self.manager.searchTerm = nil;
    [self waitForGrid:grid toCount:@[ @0, @1, @1, @0 ]];
    self.manager.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    [self waitForGrid:grid toCount:@[ @1, @1, @0, @0 ]];
}

// MARK: - Order

/**
 A catalog that every order sorts differently.
 @param live Names on air. Only the first podcast of each section is ever named here.
 @param silent How many podcasts have been silent for over a year.
 @param shift Moves activity and followers on by this many places, as a server update would.
 */
- (NSArray<PFObject *> *)sortablePodcastsWithLive:(NSArray<NSString *> *)live silent:(NSInteger)silent shift:(NSInteger)shift {
    NSMutableArray *podcasts = NSMutableArray.new;
    NSArray<NSNumber *> *ages = @[ @0, @1, @90, @800 ];
    for (NSUInteger section = 1; section < 4; section++) {
        NSInteger count = (section == 3 ? silent : 4);
        for (NSInteger item = 0; item < count; item++) {
            NSString *name = [NSString stringWithFormat:@"%c%03ld", "lres"[section], (long)item];
            PFObject *object = [self registration:name name:name state:([live containsObject:name] ? @"live" : @"offline") followers:(item * 3 + shift) % count];
            object[LWChannelFieldLastActivityAt] = [NSDate dateWithTimeIntervalSinceNow:-86400.0 * ages[section].integerValue - 60.0 * ((count - item + shift) % count)];
            [podcasts addObject:object];
        }
    }
    return podcasts;
}

/// Waits until nothing moves. Then each visible item has to show the podcast its place stands for, in the chosen order.
- (void)expectGrid:(LWChannelGridViewController *)grid sortedBy:(LWActivityOrder)order {
    XCTAssertTrue([self waitUntil:^BOOL { return !grid.isShowingAChange; }]);
    NSDictionary *expected = [LWActivitySections sectionsForCatalog:self.manager.channelsForCurrentFilterCriteria now:NSDate.date order:order];
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        NSArray *identifiers = [expected[@(section)] valueForKey:@"channelId"];
        XCTAssertEqualObjects([grid.content.channels[@(section)] valueForKey:@"channelId"], identifiers);
        XCTAssertEqual([grid.collectionView numberOfItemsInSection:section], (NSInteger)identifiers.count);
    }
    [grid.view.window layoutIfNeeded];
    NSUInteger seen = 0;
    for (NSIndexPath *place in grid.collectionView.indexPathsForVisibleItems) {
        LWChannelGridItem *item = (LWChannelGridItem *)[grid.collectionView itemAtIndexPath:place];
        if (!item) continue;
        seen++;
        XCTAssertEqualObjects(item.channel.channelId, [expected[@(place.section)][place.item] channelId], @"%@", place);
    }
    XCTAssertGreaterThan(seen, 0u);
}

/// Several hundred podcasts change places at once, and nobody arrives or leaves.
- (void)testAnotherOrderMovesEveryPodcastAndIsRemembered {
    NSUserDefaults *defaults = self.detachedDefaults;
    [LWActivitySections sectionsAfterTogglingSection:LWActivitySectionSilent inCollapsed:[NSIndexSet indexSetWithIndex:LWActivitySectionSilent] defaults:defaults];
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:[self sortablePodcastsWithLive:@[ @"r000", @"e000" ] silent:400 shift:0] defaults:defaults];
    [self expectGrid:grid sortedBy:LWActivityOrderLatest];

    for (NSNumber *order in @[ @(LWActivityOrderName), @(LWActivityOrderFollowers), @(LWActivityOrderLatest), @(LWActivityOrderFollowers) ]) {
        NSArray *before = [grid.content.channels[@(LWActivitySectionSilent)] copy];
        grid.sortOrder = order.integerValue;
        XCTAssertTrue(grid.isShowingAChange);
        [self expectGrid:grid sortedBy:order.integerValue];
        XCTAssertNotEqualObjects(grid.content.channels[@(LWActivitySectionSilent)], before);
        XCTAssertEqual([LWActivitySections orderInDefaults:defaults], order.integerValue);
    }
    LWChannelGridViewController *next = LWChannelGridViewController.new;
    next.defaults = defaults;
    XCTAssertEqual(next.sortOrder, LWActivityOrderFollowers);

    // Scrolled far down, the same movement passes through places that are not on screen.
    [grid.collectionView scrollPoint:NSMakePoint(0, NSHeight(grid.collectionView.frame) / 2)];
    grid.sortOrder = LWActivityOrderName;
    [self expectGrid:grid sortedBy:LWActivityOrderName];
}

/// The server changes activity and followers of visible podcasts, also whilst the listener's own change is still moving.
- (void)testAServerUpdateAndASecondChoiceWaitForTheMovement {
    for (NSInteger order = 0; order < LWActivityOrderCount; order++) {
        LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:[self sortablePodcastsWithLive:@[] silent:5 shift:0] defaults:nil];
        [grid setValue:NSIndexSet.indexSet forKey:@"collapsedSections"];
        [grid showCurrentContent];
        [self expectGrid:grid sortedBy:LWActivityOrderLatest];

        grid.sortOrder = (order + 1) % LWActivityOrderCount;
        [self.manager takeFetchedObjects:[self sortablePodcastsWithLive:@[] silent:5 shift:2] error:nil];
        [grid showCurrentContent];
        grid.sortOrder = order;
        [self expectGrid:grid sortedBy:order];

        [self.manager takeFetchedObjects:[self sortablePodcastsWithLive:@[] silent:5 shift:1] error:nil];
        [NSNotificationCenter.defaultCenter postNotificationName:LWChannelFollowerCountUpdatedNotification object:nil];
        [self expectGrid:grid sortedBy:order];

        [NSNotificationCenter.defaultCenter removeObserver:grid];
        [self.manager takeFetchedObjects:@[] error:nil];
    }
}

/// The first show starts and the last one ends under each order, alone and together with podcasts that pass each other.
- (void)testShowsStartAndEndUnderEveryOrder {
    for (NSInteger order = 0; order < LWActivityOrderCount; order++) {
        LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:[self sortablePodcastsWithLive:@[] silent:5 shift:0] defaults:nil];
        [grid setValue:NSIndexSet.indexSet forKey:@"collapsedSections"];
        grid.sortOrder = order;
        [grid showCurrentContent];
        [self expectGrid:grid sortedBy:order];
        NSArray *steps = @[ @[ @[ @"e000" ], @0 ], @[ @[], @0 ], @[ @[ @"s000" ], @2 ], @[ @[ @"s000", @"r000" ], @1 ], @[ @[ @"r000" ], @1 ], @[ @[], @3 ] ];
        for (NSArray *step in steps) {
            [self.manager takeFetchedObjects:[self sortablePodcastsWithLive:step[0] silent:5 shift:[step[1] integerValue]] error:nil];
            [grid showCurrentContent];
            [self expectGrid:grid sortedBy:order];
        }
        [NSNotificationCenter.defaultCenter removeObserver:grid];
        [self.manager takeFetchedObjects:@[] error:nil];
    }
}

/// An open panel closes before its podcast travels, and search results follow the order as well.
- (void)testAnotherOrderClosesThePanelAndSortsTheSearch {
    LWChannelGridViewController *grid = [self gridInWindowWithPodcasts:[self sortablePodcastsWithLive:@[] silent:5 shift:0] defaults:nil];
    [self waitForGrid:grid toCount:@[ @0, @4, @4, @0 ]];
    LWChannelGridFlowLayout *layout = (LWChannelGridFlowLayout *)grid.collectionView.collectionViewLayout;
    [layout expandDetailViewAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:LWActivitySectionRecent] completion:nil];
    XCTAssertNotNil(layout.selectedIndexPath);
    grid.sortOrder = LWActivityOrderFollowers;
    XCTAssertTrue([self waitUntil:^BOOL { return !layout.selectedIndexPath && !grid.isShowingAChange && [[grid.content.channels[@1].firstObject channelId] isEqual:@"r001"]; }]);

    self.manager.searchTerm = @"s0";
    [self waitForGrid:grid toCount:@[ @0, @0, @0, @5 ]];
    [self expectGrid:grid sortedBy:LWActivityOrderFollowers];
    grid.sortOrder = LWActivityOrderName;
    [self expectGrid:grid sortedBy:LWActivityOrderName];
}

/// The toolbar and the View menu offer the same three orders. The favorites have none to choose.
- (void)testTheToolbarAndTheMainMenuOfferTheOrders {
    self.manager.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
    LWApplicationViewController *controller = [NSClassFromString(@"LWApplicationViewController") new];
    controller.gridViewController = LWChannelGridViewController.new;
    [controller setupNotifications];
    NSArray *identifiers = [controller toolbarDefaultItemIdentifiers:nil];
    XCTAssertEqual([identifiers indexOfObject:kLWSortOrderIdentifier], [identifiers indexOfObject:kLWChannelFilterIdentifier] + 1);

    NSButton *button = (NSButton *)[controller toolbar:nil itemForItemIdentifier:kLWSortOrderIdentifier willBeInsertedIntoToolbar:YES].view;
    NSMenu *main = [NSApp _viewSubmenu].submenu.itemArray.firstObject.submenu;
    XCTAssertNotNil(button.image);
    XCTAssertTrue(button.enabled);
    XCTAssertEqualObjects(button.accessibilityLabel, NSLocalizedString(@"Sort By", nil));
    XCTAssertEqualObjects([button.menu.itemArray valueForKey:@"title"], [main.itemArray valueForKey:@"title"]);
    XCTAssertEqual(main.itemArray.count, 3u);
    for (NSMenuItem *chosen in @[ button.menu.itemArray[2], main.itemArray[1], button.menu.itemArray[0] ]) {
        [controller selectSortOrder:chosen];
        XCTAssertEqual(controller.gridViewController.sortOrder, chosen.tag);
        XCTAssertEqualObjects(button.accessibilityValue, chosen.title);
        for (NSMenuItem *item in [button.menu.itemArray arrayByAddingObjectsFromArray:main.itemArray]) {
            XCTAssertTrue([controller validateMenuItem:item]);
            XCTAssertEqual(item.state, item.tag == chosen.tag ? NSControlStateValueOn : NSControlStateValueOff);
        }
    }
    self.manager.channelFilterCriteria = LWChannelFilterCriteriaSubscribed;
    XCTAssertTrue([self waitUntil:^BOOL { return !button.enabled; }]);
    XCTAssertFalse([controller validateMenuItem:main.itemArray[0]]);
    self.manager.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
    XCTAssertTrue([self waitUntil:^BOOL { return button.enabled; }]);

    NSBundle *german = [NSBundle bundleWithPath:[NSBundle.mainBundle pathForResource:@"de" ofType:@"lproj"]];
    NSArray *keys = @[ @"Sort By", @"Latest Activity", @"Alphabetical", @"Followers" ];
    NSArray *texts = @[ @"Sortieren nach", @"Aktualität", @"Alphabetisch", @"Follower" ];
    for (NSUInteger index = 0; index < keys.count; index++) XCTAssertEqualObjects([german localizedStringForKey:keys[index] value:nil table:nil], texts[index]);
}

// MARK: - Item

- (void)testAnItemShowsTheListenersOfTheRegistrationOnAir {
    LWChannelGridItem *item = LWChannelGridItem.new;
    (void)item.view;
    item.channel = [self loadTalkInState:@"offline" andState:@"live"];

    [self.manager handleLiveQueryEvent:LWLiveQueryEventUpdate forChannelObject:@{
        kLWChannelObjectIdKey: @"grid-b", LWChannelFieldState: @"live", LWChannelFieldListenerCount: @9,
    }];

    XCTAssertEqualObjects(item.contentView.channelStatusLabel.stringValue,
                          ([NSString stringWithFormat:[NSString listenerCountPluralFormatString], (NSInteger)9]));
}

/// One registration taking over from another is still the same podcast playing.
- (void)testThePlayButtonFollowsAnyRegistration {
    LWChannelGridItemControlView *controls = LWChannelGridItemControlView.new;
    controls.channel = [self loadTalkInState:@"live" andState:@"live"];
    LWChannel *first = [self.manager loadedChannelWithId:@"grid-a"];
    LWChannel *second = [self.manager loadedChannelWithId:@"grid-b"];
    LWChannel *other = [self.manager loadedChannelWithId:@"grid-c"];

    // Handed over directly, because the notification would reach the player's other observers as well.
    void (^change)(LWChannel *, LWChannel *) = ^(LWChannel *playing, LWChannel *replaced) {
        [controls performSelector:@selector(handlePlayerDidChangedChannelNotification:)
                       withObject:[NSNotification notificationWithName:LWPlayerDidChangedChannelNotification object:nil userInfo:@{
            kUserInfoPlayingChannelKey: playing, kUserInfoReplacedChannelKey: replaced }]];
    };

    change(second, other);
    XCTAssertEqual(controls.playPauseButton.state, NSControlStateValueOn);
    change(first, second);
    XCTAssertEqual(controls.playPauseButton.state, NSControlStateValueOn);
    change(other, first);
    XCTAssertEqual(controls.playPauseButton.state, NSControlStateValueOff);
}

// MARK: - Announcements

- (void)testABroadcastIsAnnouncedOnceForAllRegistrations {
    [self loadTalkInState:@"offline" andState:@"offline"];
    LWLiveAnnouncer *announcer = [[LWLiveAnnouncer alloc] initPrivate];

    XCTAssertTrue([announcer shouldAnnounceChannelId:@"grid-b" inState:LWChannelStateLive]);
    XCTAssertFalse([announcer shouldAnnounceChannelId:@"grid-b" inState:LWChannelStateLive]);
    XCTAssertFalse([announcer shouldAnnounceChannelId:@"grid-a" inState:LWChannelStateLive]);

    // The next broadcast is announced again.
    XCTAssertFalse([announcer shouldAnnounceChannelId:@"grid-a" inState:LWChannelStateOffline]);
    XCTAssertFalse([announcer shouldAnnounceChannelId:@"grid-b" inState:LWChannelStateOffline]);
    XCTAssertTrue([announcer shouldAnnounceChannelId:@"grid-a" inState:LWChannelStateLive]);
}

/// The backend notifies for the stored registration and knows nothing of the other one.
- (void)testAFollowedPodcastIsAnnouncedOnlyWhereTheBackendIsSilent {
    [self loadTalkInState:@"offline" andState:@"offline"];
    self.user[kChannelsKeyPath] = @[ @"grid-a" ];

    XCTAssertFalse([[[LWLiveAnnouncer alloc] initPrivate] shouldAnnounceChannelId:@"grid-a" inState:LWChannelStateLive]);
    XCTAssertTrue([[[LWLiveAnnouncer alloc] initPrivate] shouldAnnounceChannelId:@"grid-b" inState:LWChannelStateLive]);
}

@end
