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
#import "LWChannel.h"
#import "LWChannelGridItemControlView.h"
#import "LWChannelGridViewController.h"
#import "LWLiveAnnouncer.h"
#import "LWPlayerPlayPauseButton.h"
#import "NSDictionary+Podlive.h"
#import "NSString+Podlive.h"
#import "PFUser+Podlive.h"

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
@property (nonatomic, readonly) NSArray<LWChannel *> *liveChannels;
@property (nonatomic, readonly) NSArray<LWChannel *> *offlineChannels;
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
    LWChannelManager *manager = self.manager;
    [self addTeardownBlock:^{
        [manager takeCorrections:nil];
        [manager setValue:live forKey:@"liveChannels"];
        [manager setValue:offline forKey:@"offlineChannels"];
        manager.channelFilterCriteria = criteria;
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

/// A grid that shows what the manager holds.
- (LWChannelGridViewController *)grid {
    LWChannelGridViewController *grid = LWChannelGridViewController.new;
    [grid setupNotifications];
    [grid setValue:self.manager.channelsForCurrentFilterCriteria forKey:@"channels"];
    return grid;
}

/// Waits for the grid to hold these podcasts off air, in this order.
- (void)waitForGrid:(LWChannelGridViewController *)grid toShow:(NSArray<NSString *> *)identifiers {
    NSPredicate *shown = [NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) {
        return [[grid.offlineChannels valueForKey:@"channelId"] isEqual:identifiers];
    }];
    [self waitForExpectations:@[ [self expectationForPredicate:shown evaluatedWithObject:grid handler:nil] ] timeout:3];
}

// MARK: - Grid

- (void)testEachRegistrationLeadsToTheSamePlaceInTheGrid {
    LWChannel *card = [self loadTalkInState:@"offline" andState:@"live"];
    LWChannelGridViewController *grid = self.grid;

    XCTAssertEqualObjects(grid.liveChannels, @[ card ]);
    XCTAssertEqualObjects([grid.offlineChannels valueForKey:@"channelId"], @[ @"grid-c" ]);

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
    XCTAssertTrue([self.user isSubscribedToChannel:grid.offlineChannels.firstObject]);
}

/// The corrections can arrive after the grid is on screen.
- (void)testTheGridFollowsCorrectionsThatArriveLater {
    [self loadTalkInState:@"offline" andState:@"offline"];
    LWChannelGridViewController *grid = self.grid;
    XCTAssertEqual(grid.offlineChannels.count, 2u);

    [self.manager takeCorrections:@{ @"split": @[ @"grid-b" ] }];
    [self waitForGrid:grid toShow:@[ @"grid-a", @"grid-b", @"grid-c" ]];

    [self.manager takeCorrections:@{ @"merge": @[ @[ @"grid-a", @"grid-b", @"grid-c" ] ] }];
    [self waitForGrid:grid toShow:@[ @"grid-a" ]];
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
