#import <XCTest/XCTest.h>
#import "LWAirPlayBrowser.h"
#import "LWAirPlayDestination.h"
#import "LWAirPlayOutput.h"
#import "LWAirPlayReceiver.h"
#import "LWAirPlayViewController.h"
#import "LWAudioStream.h"
#import "LWChannel.h"
#import "LWChannelManager.h"
#import "LWLivePlayer.h"
#import "LWPlaybackSession_Private.h"
#import "LWPlayerPanel.h"
#import "NSUserDefaults+Playback.h"

/// Reports only what a test tells it to. No network access takes place.
@interface LWSilentBrowser : LWAirPlayBrowser
/// Counts both ends of a search.
@property (nonatomic) NSUInteger starts, stops;
/// Reason that `problem` returns, initially none.
@property (nonatomic) LWAirPlayBrowserProblem refusal;
@end

@implementation LWSilentBrowser
- (void)start { self.starts++; }
- (void)stop { self.stops++; }
- (LWAirPlayBrowserProblem)problem { return self.refusal; }
/// Deliver a complete set as the package does.
- (void)report:(NSArray<LWAirPlayReceiver *> *)receivers { if (self.receiversChangedHandler) self.receiversChangedHandler(receivers); }
@end

/// Holds every request until the test answers it. No speaker is contacted.
@interface LWSilentOutput : LWAirPlayOutput
/// Answer to the open, add or remove request in progress.
@property (nonatomic, copy, nullable) void (^reply)(NSError *_Nullable error);
/// Counts open, add and remove requests.
@property (nonatomic) NSUInteger requests;
/// Speaker or `@""` for the group, followed by the level, in the order sent.
@property (nonatomic, strong) NSMutableArray<NSArray *> *writes;
/// Unanswered level requests, oldest first.
@property (nonatomic, strong) NSMutableArray<void (^)(NSError *_Nullable)> *writeReplies;
/// Levels the speakers report.
@property (nonatomic, copy) NSDictionary<NSString *, NSNumber *> *levels;
@property (nonatomic, strong, nullable) NSNumber *average;
@property (nonatomic) NSUInteger buffers;
@property (nonatomic) BOOL closed;
/// Shared with the stream to compare the order of both.
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@end

@implementation LWSilentOutput
- (void)openWithCompletionHandler:(void (^)(NSError *))handler { self.requests++; self.reply = handler; }
- (void)addReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSError *))handler { self.requests++; self.reply = handler; }
- (void)removeReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSError *))handler { self.requests++; self.reply = handler; }
- (void)setVolume:(float)volume forReceiverIdentifier:(NSString *)identifier completionHandler:(void (^)(NSError *))handler {
    if (!self.writes) { self.writes = NSMutableArray.new; self.writeReplies = NSMutableArray.new; }
    [self.writes addObject:@[identifier ?: @"", @(volume)]];
    [self.writeReplies addObject:[handler copy]];
}
- (NSDictionary<NSString *, NSNumber *> *)speakerVolumes { return self.levels ?: @{}; }
- (NSNumber *)groupVolume { return self.average; }
- (void)writeBuffer:(AVAudioPCMBuffer *)buffer { self.buffers++; }
- (NSUInteger)discardHeldAudio { [self.log addObject:@"discard"]; return 0; }
- (void)close { self.closed = YES; }
/// A request is answered once, like the real one.
- (void)answer:(NSError *)error {
    void (^reply)(NSError *) = self.reply;
    self.reply = nil;
    if (reply) reply(error);
}
- (void)answerWrite:(NSError *)error {
    void (^reply)(NSError *) = self.writeReplies.firstObject;
    if (!reply) return;
    [self.writeReplies removeObjectAtIndex:0];
    reply(error);
}
@end

/// Replaces both objects that would reach the network.
@interface LWSilentDestination : LWAirPlayDestination
@property (nonatomic, strong) NSMutableArray<LWSilentBrowser *> *browsers;
@property (nonatomic, strong) NSMutableArray<LWSilentOutput *> *outputs;
/// Applied to the next search.
@property (nonatomic) LWAirPlayBrowserProblem refusal;
/// Handed to every output.
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@end

@implementation LWSilentDestination
- (LWAirPlayBrowser *)makeBrowser {
    if (!self.browsers) self.browsers = NSMutableArray.new;
    LWSilentBrowser *browser = LWSilentBrowser.new;
    browser.refusal = self.refusal;
    [self.browsers addObject:browser];
    return browser;
}
- (LWAirPlayOutput *)makeOutputForReceiver:(LWAirPlayReceiver *)receiver {
    if (!self.outputs) self.outputs = NSMutableArray.new;
    LWSilentOutput *output = [[LWSilentOutput alloc] initWithReceiver:receiver senderName:@"Test"];
    output.log = self.log;
    [self.outputs addObject:output];
    return output;
}
@end

/// Trigger the end of the patience without waiting for it.
@interface LWAirPlaySpeakerSearch (AirPlayFixture)
- (void)patienceEnded;
@end

/// Reach the search behind the destination.
@interface LWAirPlayDestination (AirPlayFixture)
@property (nonatomic, readonly) LWAirPlaySpeakerSearch *speakerSearch;
@end

/// Records its lifetime without opening a connection.
@interface LWSilentStream : LWAudioStream
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@property (nonatomic) NSUInteger starts;
@end

@implementation LWSilentStream
- (void)play { self.starts++; [self.log addObject:@"play"]; }
- (void)stop { [self.log addObject:@"stop"]; }
@end

/// Plays silent streams to a silent destination.
@interface LWSilentPlayer : LWLivePlayer
@property (nonatomic, strong) NSMutableArray<LWSilentStream *> *streams;
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@end

@implementation LWSilentPlayer
- (LWAirPlayDestination *)airPlayDestinationWithDefaults:(NSUserDefaults *)defaults {
    self.log = NSMutableArray.new;
    self.streams = NSMutableArray.new;
    LWSilentDestination *destination = [[LWSilentDestination alloc] initWithDefaults:defaults];
    destination.log = self.log;
    return destination;
}
- (LWAudioStream *)streamForURL:(NSURL *)url {
    LWSilentStream *stream = [[LWSilentStream alloc] initWithURL:url];
    stream.log = self.log;
    [self.streams addObject:stream];
    return stream;
}
@end

/// A live podcast with a direct address and no backend object.
@interface LWSilentPodcast : LWChannel
@property (nonatomic, copy) NSString *identifier;
@end

@implementation LWSilentPodcast
- (NSString *)channelId { return self.identifier; }
- (NSURL *)streamURL { return [NSURL URLWithString:@"https://example.invalid/live"]; }
- (BOOL)isEnabled { return YES; }
- (LWChannelState)state { return LWChannelStateLive; }
@end

@interface LWChannelManager (AirPlayFixture)
- (instancetype)initSingleton;
@end

/// Supplies two podcasts without a query.
@interface LWSilentCatalog : LWChannelManager
@property (nonatomic, copy) NSArray<LWChannel *> *published;
@end

@implementation LWSilentCatalog
- (NSArray<LWChannel *> *)liveChannels { return self.published; }
@end

/// Feed observed levels to the real sender without opening a group.
@interface LWAirPlayOutput (AirPlayFixture)
- (void)publishObservedSessionVolumes:(NSDictionary<NSString *, NSNumber *> *)volumes groupVolume:(nullable NSNumber *)groupVolume;
@end

/// Row of the sheet, filled by the page and never shown.
@interface LWAirPlayCell : UITableViewCell
@property (nonatomic, copy) NSString *item;
@property (nonatomic, readonly, nullable) UISlider *slider;
@end

/// Read the page without rendering it.
@interface LWAirPlayViewController (AirPlayFixture)
@property (nonatomic, readonly) UITableViewDiffableDataSource<NSString *, NSString *> *rows;
@property (nonatomic, readonly) UIVisualEffectView *groupBar;
@property (nonatomic, readonly) UISlider *groupSlider;
- (void)updateCell:(LWAirPlayCell *)cell;
@end

/// Keeps the text of every message instead of presenting it.
@interface LWSilentPage : LWAirPlayViewController
@property (nonatomic, strong) NSMutableArray<NSString *> *messages;
@end

@implementation LWSilentPage
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    if (!self.messages) self.messages = NSMutableArray.new;
    [self.messages addObject:((UIAlertController *)controller).message ?: @""];
}
@end

/// Read the slider without extending the public panel.
@interface LWPlayerPanel (AirPlayFixture)
@property (nonatomic, readonly) UISlider *volume;
@property (nonatomic, readonly) UIButton *outputs;
@end

/// No test reaches a network, a speaker or an audio device.
@interface LWAirPlayTests : XCTestCase
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWSilentDestination *destination;
@property (nonatomic, strong) LWAirPlayReceiver *kitchen;
@property (nonatomic, strong) LWAirPlayReceiver *office;
/// Failures reported to the sheet, in order.
@property (nonatomic, strong) NSMutableArray<NSNumber *> *failures;
@end

@implementation LWAirPlayTests

- (void)setUp {
    [super setUp];
    NSString *suite = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(self.class), NSUUID.UUID.UUIDString];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.defaults = defaults;
    self.kitchen = [self receiver:@"Kitchen"];
    self.office = [self receiver:@"Office"];
    self.destination = [[LWSilentDestination alloc] initWithDefaults:defaults];
    [self recordFailuresOf:self.destination];
}

- (LWAirPlayReceiver *)receiver:(NSString *)name {
    return [[LWAirPlayReceiver alloc] initWithIdentifier:name.lowercaseString name:name host:@"example.invalid" port:7000 model:@"" manufacturer:@""];
}

- (void)recordFailuresOf:(LWAirPlayDestination *)destination {
    NSMutableArray<NSNumber *> *failures = NSMutableArray.new;
    self.failures = failures;
    destination.failureHandler = ^(LWAirPlayFailure failure, NSArray<LWAirPlayReceiver *> *receivers) { [failures addObject:@(failure)]; };
}

- (NSError *)error:(LWAirPlayOutputError)code { return [NSError errorWithDomain:LWAirPlayOutputErrorDomain code:code userInfo:nil]; }

/// Connect without a saved level, so the confirmation is immediate.
- (LWSilentOutput *)connect:(LWAirPlayReceiver *)receiver to:(LWSilentDestination *)destination {
    [destination toggleReceiver:receiver];
    LWSilentOutput *output = destination.outputs.lastObject;
    [output answer:nil];
    return output;
}

- (LWSilentOutput *)connectGroup {
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    [self.destination toggleReceiver:self.office];
    [output answer:nil];
    return output;
}

/// Restored levels are collected on the main queue. Everything queued before this has run when it returns.
- (void)drainMainQueue {
    XCTestExpectation *drained = [self expectationWithDescription:@"Main queue"];
    dispatch_async(dispatch_get_main_queue(), ^{ [drained fulfill]; });
    [self waitForExpectations:@[drained] timeout:1];
}

/// @returns A page that has appeared and lists both speakers.
- (LWSilentPage *)pageForPlayer:(LWSilentPlayer *)player {
    LWSilentPage *page = [[LWSilentPage alloc] initWithPlayer:player];
    [page loadViewIfNeeded];
    [page beginAppearanceTransition:YES animated:NO];
    [page endAppearanceTransition];
    [((LWSilentDestination *)player.airPlay).browsers.lastObject report:@[self.kitchen, self.office]];
    return page;
}

/// @returns The row as the page would fill it now.
- (LWAirPlayCell *)cell:(NSString *)item on:(LWAirPlayViewController *)page {
    LWAirPlayCell *cell = [[LWAirPlayCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.item = item;
    [page updateCell:cell];
    return cell;
}

/// @returns A player with two live podcasts that never opens a connection.
- (LWSilentPlayer *)silentPlayer {
    LWSilentCatalog *catalog = [[LWSilentCatalog alloc] initSingleton];
    NSMutableArray<LWChannel *> *podcasts = NSMutableArray.new;
    for (NSString *identifier in @[@"first", @"second"]) {
        LWSilentPodcast *podcast = [[LWSilentPodcast alloc] initWithObject:nil];
        podcast.identifier = identifier;
        [podcasts addObject:podcast];
    }
    catalog.published = podcasts;
    return [[LWSilentPlayer alloc] initWithCatalog:catalog defaults:self.defaults];
}

// MARK: - Destination

- (void)testPhoneStaysConfirmedUntilSpeakerAccepts {
    __block NSUInteger routes = 0;
    self.destination.routeChanged = ^{ routes++; };
    [self.destination toggleReceiver:self.kitchen];
    XCTAssertEqualObjects(self.destination.pending, self.kitchen);
    XCTAssertFalse(self.destination.isActive);
    XCTAssertNil(self.destination.audioHandler);
    XCTAssertEqual(routes, 0);

    [self.destination.outputs.lastObject answer:nil];
    XCTAssertNil(self.destination.pending);
    XCTAssertEqualObjects(self.destination.selected, @[self.kitchen]);
    XCTAssertNotNil(self.destination.audioHandler);
    XCTAssertEqual(routes, 1);
}

- (void)testRejectionKeepsPhone {
    __block NSUInteger routes = 0;
    self.destination.routeChanged = ^{ routes++; };
    [self.destination toggleReceiver:self.kitchen];
    LWSilentOutput *output = self.destination.outputs.lastObject;
    [output answer:[self error:LWAirPlayOutputErrorPairingRefused]];
    XCTAssertFalse(self.destination.isActive);
    XCTAssertNil(self.destination.pending);
    XCTAssertTrue(output.closed);
    XCTAssertEqual(routes, 0);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureRejected)]);
}

- (void)testRefusalNamesTheSettingBehindIt {
    NSDictionary<NSString *, NSString *> *expected = @{@"Mac16,11": @"AirDrop", @"iMac21,1": @"AirDrop", @"AudioAccessory5,1": @"Home", @"AppleTV11,1": @"Home", @"": @"password"};
    [expected enumerateKeysAndObjectsUsingBlock:^(NSString *model, NSString *hint, BOOL *stop) {
        LWAirPlayReceiver *receiver = [[LWAirPlayReceiver alloc] initWithIdentifier:model name:@"Studio" host:@"example.invalid" port:7000 model:model manufacturer:@""];
        XCTAssertTrue([receiver.refusalMessage hasPrefix:@"Studio"], @"%@", receiver.refusalMessage);
        XCTAssertFalse([receiver.refusalMessage containsString:@"$@"]);
        XCTAssertTrue([receiver.refusalMessage containsString:hint], @"%@", receiver.refusalMessage);
    }];
}

- (void)testFailedMemberLeavesGroupPlaying {
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    [self.destination toggleReceiver:self.office];
    [output answer:[self error:LWAirPlayOutputErrorUnreachable]];
    XCTAssertEqualObjects(self.destination.selected, @[self.kitchen]);
    XCTAssertFalse(output.closed);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureConnection)]);
}

- (void)testRepeatedTapsStartOneConnection {
    [self.destination toggleReceiver:self.kitchen];
    [self.destination toggleReceiver:self.kitchen];
    [self.destination toggleReceiver:self.office];
    XCTAssertEqual(self.destination.outputs.count, 1);
    XCTAssertEqual(self.destination.outputs.lastObject.requests, 1);
    [self.destination.outputs.lastObject answer:nil];
    XCTAssertEqualObjects(self.destination.selected, @[self.kitchen]);
}

- (void)testLateAnswerCannotUndoReturnToPhone {
    [self.destination toggleReceiver:self.kitchen];
    LWSilentOutput *output = self.destination.outputs.lastObject;
    [self.destination returnToPhone];
    XCTAssertTrue(output.closed);
    [output answer:nil];
    XCTAssertFalse(self.destination.isActive);
    XCTAssertEqualObjects(self.destination.selected, @[]);
    XCTAssertEqual(self.failures.count, 0);
}

- (void)testGroupReturnsToPhoneAtOnce {
    LWSilentOutput *output = [self connectGroup];
    XCTAssertEqual(self.destination.selected.count, 2);
    [self.destination returnToPhone];
    XCTAssertTrue(output.closed);
    XCTAssertFalse(self.destination.isActive);
    XCTAssertNil(self.destination.audioHandler);
}

- (void)testDeselectingMembersEndsOnPhone {
    LWSilentOutput *output = [self connectGroup];
    [self.destination toggleReceiver:self.kitchen];
    XCTAssertEqual(self.destination.selected.count, 2);
    [output answer:nil];
    XCTAssertEqualObjects(self.destination.selected, @[self.office]);
    [self.destination toggleReceiver:self.office];
    XCTAssertFalse(self.destination.isActive);
}

- (void)testLostMemberLeavesRestOfGroup {
    LWSilentOutput *output = [self connectGroup];
    output.receiverLostHandler(self.kitchen.identifier);
    XCTAssertEqualObjects(self.destination.selected, @[self.office]);
    XCTAssertTrue(self.destination.isActive);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureLost)]);
}

- (void)testLosingLastSpeakerReturnsToPhoneOnce {
    __block NSUInteger routes = 0;
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    self.destination.routeChanged = ^{ routes++; };
    output.endedHandler();
    output.endedHandler();
    XCTAssertFalse(self.destination.isActive);
    XCTAssertEqual(routes, 1);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureLost)]);
}

- (void)testFailedRemovalKeepsMember {
    LWSilentOutput *output = [self connectGroup];
    [self.destination toggleReceiver:self.office];
    [output answer:[self error:LWAirPlayOutputErrorSenderFailed]];
    XCTAssertNil(self.destination.pending);
    XCTAssertEqualObjects(self.destination.selected, (@[self.kitchen, self.office]));
    XCTAssertFalse(output.closed);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureRemoval)]);
}

/// The sender no longer knows a lost speaker, so its removal fails although the speaker is gone.
- (void)testSpeakerLostDuringRemovalIsReportedOnce {
    LWSilentOutput *output = [self connectGroup];
    [self.destination toggleReceiver:self.office];
    output.receiverLostHandler(self.office.identifier);
    [output answer:[self error:LWAirPlayOutputErrorSenderFailed]];
    XCTAssertNil(self.destination.pending);
    XCTAssertEqualObjects(self.destination.selected, @[self.kitchen]);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureLost)]);
}

- (void)testSpeakerEndingBeforeItsLevelIsRestoredKeepsPhone {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    [self.defaults setFloat:0.25f forKey:@"AirPlayVolume.kitchen"];
    __block NSUInteger routes = 0;
    self.destination.routeChanged = ^{ routes++; };
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    output.endedHandler();
    [output answerWrite:nil];
    [self drainMainQueue];
    XCTAssertFalse(self.destination.isActive);
    XCTAssertNil(self.destination.pending);
    XCTAssertTrue(output.closed);
    XCTAssertEqual(routes, 0);
    XCTAssertEqualObjects(self.failures, @[@(LWAirPlayFailureConnection)]);
}

// MARK: - Search

- (void)testSearchReportsItsStates {
    XCTAssertEqual(self.destination.search, LWAirPlaySearchIdle);
    [self.destination startDiscovery];
    [self.destination startDiscovery];
    XCTAssertEqual(self.destination.browsers.count, 1);
    XCTAssertEqual(self.destination.search, LWAirPlaySearchRunning);
    [self.destination.speakerSearch patienceEnded];
    XCTAssertEqual(self.destination.search, LWAirPlaySearchEmpty);
    [self.destination.browsers.lastObject report:@[self.office, self.kitchen]];
    XCTAssertEqual(self.destination.search, LWAirPlaySearchFound);
    XCTAssertEqualObjects(self.destination.receivers, (@[self.kitchen, self.office]));
}

- (void)testDeniedSearchCanStartAgain {
    self.destination.refusal = LWAirPlayBrowserProblemDenied;
    [self.destination startDiscovery];
    XCTAssertEqual(self.destination.search, LWAirPlaySearchDenied);
    self.destination.refusal = LWAirPlayBrowserProblemNone;
    [self.destination startDiscovery];
    XCTAssertEqual(self.destination.browsers.count, 2);
    XCTAssertEqual(self.destination.search, LWAirPlaySearchRunning);
}

- (void)testSelectedSpeakerOutlivesSearch {
    [self.destination startDiscovery];
    [self.destination.browsers.lastObject report:@[self.kitchen, self.office]];
    [self connect:self.kitchen to:self.destination];
    [self.destination.browsers.lastObject report:@[]];
    XCTAssertEqualObjects(self.destination.receivers, @[self.kitchen]);
    [self.destination stopDiscovery];
    XCTAssertTrue(self.destination.isActive);
    XCTAssertEqualObjects(self.destination.receivers, @[self.kitchen]);
}

// MARK: - Volume

- (void)testUnavailableLevelCannotBeChanged {
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    XCTAssertNil([self.destination volumeForIdentifier:self.kitchen.identifier]);
    XCTAssertNil([self.destination volumeForIdentifier:nil]);
    [self.destination setVolume:0.5f forIdentifier:self.kitchen.identifier];
    XCTAssertEqual(output.writes.count, 0);
}

- (void)testFailedLevelKeepsConfirmedAndSavedOnes {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    output.levels = @{self.kitchen.identifier: @0.5f};
    [self.destination setVolume:0.5f forIdentifier:self.kitchen.identifier];
    [output answerWrite:nil];
    [self.destination setVolume:0.75f forIdentifier:self.kitchen.identifier];
    XCTAssertTrue([self.destination isAdjustingIdentifier:self.kitchen.identifier]);
    [output answerWrite:[self error:LWAirPlayOutputErrorSenderFailed]];
    XCTAssertFalse([self.destination isAdjustingIdentifier:self.kitchen.identifier]);
    XCTAssertEqualObjects([self.destination volumeForIdentifier:self.kitchen.identifier], @0.5f);

    /// A new connection receives the level that was confirmed, not the one that failed.
    [self.destination returnToPhone];
    [self connect:self.kitchen to:self.destination];
    XCTAssertEqualObjects(self.destination.outputs.lastObject.writes, (@[@[self.kitchen.identifier, @0.5f]]));
}

- (void)testDragSendsOnlyNewestWaitingLevel {
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    output.average = @1;
    for (NSNumber *level in @[@0.75f, @0.5f, @0.25f]) [self.destination setVolume:level.floatValue forIdentifier:nil];
    [output answerWrite:nil];
    XCTAssertEqualObjects(output.writes, (@[@[@"", @0.75f], @[@"", @0.25f]]));
}

- (void)testSavedLevelIsAppliedBeforeSound {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    [self.defaults setFloat:0.25f forKey:@"AirPlayVolume.kitchen"];
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    XCTAssertEqualObjects(output.writes, (@[@[@"kitchen", @0.25f]]));
    XCTAssertNil(self.destination.audioHandler);
    [output answerWrite:nil];
    [self drainMainQueue];
    XCTAssertNotNil(self.destination.audioHandler);
    XCTAssertEqual([self.defaults floatForKey:@"AirPlayVolume.kitchen"], 0.25f);
}

- (void)testLevelsFollowPodcastPreference {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    [self.destination adoptChannel:@"first"];
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    output.levels = @{@"kitchen": @0.5f};
    [self.destination setVolume:0.5f forIdentifier:@"kitchen"];
    [output answerWrite:nil];

    /// The second podcast has no saved level, so the speaker keeps its own.
    [self.destination adoptChannel:@"second"];
    XCTAssertEqual(output.writes.count, 1);
    XCTAssertNil([self.defaults objectForKey:@"AirPlayVolume.second.kitchen"]);
    [self.destination adoptChannel:@"first"];
    XCTAssertEqualObjects(output.writes.lastObject, (@[@"kitchen", @0.5f]));
    XCTAssertNil([self.defaults objectForKey:@"AirPlayVolume.kitchen"]);
}

/// A second speaker without a level leaves the first one's equal and removes only the average.
- (void)testUnreadableMemberLevelRemovesGroupLevel {
    LWAirPlayOutput *output = [[LWAirPlayOutput alloc] initWithReceivers:@[self.kitchen, self.office] senderName:@"Test"];
    __block NSUInteger reports = 0;
    output.volumeChangedHandler = ^(NSDictionary<NSString *, NSNumber *> *volumes, NSNumber *group) { reports++; };
    [output publishObservedSessionVolumes:@{@"kitchen": @0.5f} groupVolume:@0.5f];
    XCTAssertNotNil(output.groupVolume);
    XCTAssertNoThrow([output publishObservedSessionVolumes:@{@"kitchen": @0.5f} groupVolume:nil]);
    XCTAssertNil(output.groupVolume);
    XCTAssertNotNil(output.speakerVolumes[@"kitchen"]);
    XCTAssertEqual(reports, 2);
    [output publishObservedSessionVolumes:@{@"kitchen": @0.5f} groupVolume:nil];
    XCTAssertEqual(reports, 2);
}

- (void)testGroupLevelSavesEveryMemberAcrossRouteSwitches {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    LWSilentOutput *output = [self connectGroup];
    output.levels = @{@"kitchen": @0.25f, @"office": @0.75f};
    output.average = @0.5f;
    [self.destination setVolume:0.5f forIdentifier:nil];
    XCTAssertNil([self.defaults objectForKey:@"AirPlayVolume.kitchen"]);
    [output answerWrite:nil];

    [self.destination returnToPhone];
    LWSilentOutput *next = [self connect:self.kitchen to:self.destination];
    XCTAssertEqualObjects(next.writes, (@[@[@"kitchen", @0.25f]]));
    [next answerWrite:nil];
    [self drainMainQueue];
    [self.destination returnToPhone];
    XCTAssertEqual([self.defaults floatForKey:@"AirPlayVolume.kitchen"], 0.25f);
    XCTAssertEqual([self.defaults floatForKey:@"AirPlayVolume.office"], 0.75f);
}

- (void)testAddedMemberReceivesItsSavedLevel {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourGlobal;
    [self.defaults setFloat:0.25f forKey:@"AirPlayVolume.office"];
    LWSilentOutput *output = [self connectGroup];
    XCTAssertEqual(self.destination.selected.count, 2);
    XCTAssertEqualObjects(output.writes, (@[@[@"office", @0.25f]]));
}

- (void)testPodcastChangeDuringConnectionRestoresItsLevels {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    [self.defaults setFloat:0.25f forKey:@"AirPlayVolume.first.kitchen"];
    [self.defaults setFloat:0.75f forKey:@"AirPlayVolume.second.kitchen"];
    [self.destination adoptChannel:@"first"];
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    [self.destination adoptChannel:@"second"];
    [output answerWrite:nil];
    [self drainMainQueue];
    XCTAssertTrue(self.destination.isActive);
    XCTAssertEqualObjects(output.writes, (@[@[@"kitchen", @0.25f], @[@"kitchen", @0.75f]]));
    XCTAssertEqual([self.defaults floatForKey:@"AirPlayVolume.first.kitchen"], 0.25f);
    XCTAssertEqual([self.defaults floatForKey:@"AirPlayVolume.second.kitchen"], 0.75f);
}

- (void)testLateConfirmationBelongsToPreviousPodcast {
    self.defaults.volumeLevelPersistenceBehaviour = LWPlayerVolumeLevelPersistenceBehaviourPerChannel;
    [self.destination adoptChannel:@"first"];
    LWSilentOutput *output = [self connect:self.kitchen to:self.destination];
    output.levels = @{@"kitchen": @0.5f};
    [self.destination setVolume:0.5f forIdentifier:@"kitchen"];
    [self.destination setVolume:0.75f forIdentifier:@"kitchen"];
    [self.destination adoptChannel:@"second"];
    [output answerWrite:nil];
    XCTAssertEqual(output.writes.count, 1);
    XCTAssertEqual([self.defaults floatForKey:@"AirPlayVolume.first.kitchen"], 0.5f);
    XCTAssertNil([self.defaults objectForKey:@"AirPlayVolume.second.kitchen"]);
}

// MARK: - Playback

- (void)testRouteSwitchKeepsOneStream {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    XCTAssertTrue([player requestIdentifier:@"first"]);
    LWSilentStream *stream = player.streams.lastObject;
    XCTAssertFalse(stream.isLocalOutputSilenced);
    XCTAssertNil(stream.audioHandler);

    LWSilentOutput *output = [self connect:self.kitchen to:destination];
    XCTAssertTrue(stream.isLocalOutputSilenced);
    stream.audioHandler([[AVAudioPCMBuffer alloc] initWithPCMFormat:[[AVAudioFormat alloc] initStandardFormatWithSampleRate:PA_SAMPLE_RATE channels:PA_CHANNELS] frameCapacity:1]);
    XCTAssertEqual(output.buffers, 1);

    [destination returnToPhone];
    XCTAssertFalse(stream.isLocalOutputSilenced);
    XCTAssertNil(stream.audioHandler);
    XCTAssertEqual(player.streams.count, 1);
    XCTAssertEqual(stream.starts, 1);
    [player stop];
}

- (void)testPodcastChangeKeepsSpeakersAndDiscardsOldAudio {
    LWSilentPlayer *player = self.silentPlayer;
    [player requestIdentifier:@"first"];
    LWSilentOutput *output = [self connect:self.kitchen to:(LWSilentDestination *)player.airPlay];
    [player.log removeAllObjects];
    [player requestIdentifier:@"second"];
    XCTAssertEqualObjects(player.currentChannel.channelId, @"second");
    XCTAssertEqualObjects(player.log, (@[@"stop", @"discard", @"play"]));
    XCTAssertEqual(player.streams.count, 2);
    XCTAssertTrue(player.streams.lastObject.isLocalOutputSilenced);
    XCTAssertNotNil(player.streams.lastObject.audioHandler);
    XCTAssertEqual(output.requests, 1);
    XCTAssertFalse(output.closed);
    [player stop];
}

- (void)testSpeakersSurvivePauseAndResume {
    LWSilentPlayer *player = self.silentPlayer;
    [player requestIdentifier:@"first"];
    player.streams.lastObject.statusHandler(LWAudioStreamStatusPlaying, nil);
    LWSilentOutput *output = [self connect:self.kitchen to:(LWSilentDestination *)player.airPlay];
    [player pause];
    XCTAssertEqual(player.status, LWPlayerStatusPaused);
    XCTAssertTrue(player.airPlay.isActive);
    [player resumeLive];
    XCTAssertEqual(player.streams.count, 2);
    XCTAssertTrue(player.streams.lastObject.isLocalOutputSilenced);
    XCTAssertEqual(output.requests, 1);
    [player stop];
}

- (void)testPauseDiscardsHeldAudioBeforeResume {
    LWSilentPlayer *player = self.silentPlayer;
    [player requestIdentifier:@"first"];
    player.streams.lastObject.statusHandler(LWAudioStreamStatusPlaying, nil);
    [self connect:self.kitchen to:(LWSilentDestination *)player.airPlay];
    [player.log removeAllObjects];
    [player pause];
    XCTAssertEqualObjects(player.log, (@[@"stop", @"discard"]));
    [player resumeLive];
    XCTAssertEqualObjects(player.log.lastObject, @"play");
    XCTAssertEqual([player.log indexOfObject:@"play"], player.log.count - 1);
    XCTAssertNotNil(player.streams.lastObject.audioHandler);
    [player stop];
}

- (void)testRouteChangedDuringPauseAppliesOnResume {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    [player requestIdentifier:@"first"];
    player.streams.lastObject.statusHandler(LWAudioStreamStatusPlaying, nil);
    [player pause];
    LWSilentOutput *output = [self connect:self.kitchen to:destination];
    XCTAssertEqual(player.streams.count, 1);
    [player resumeLive];
    XCTAssertEqual(player.streams.count, 2);
    XCTAssertTrue(player.streams.lastObject.isLocalOutputSilenced);

    player.streams.lastObject.statusHandler(LWAudioStreamStatusPlaying, nil);
    [player pause];
    output.endedHandler();
    XCTAssertEqual(player.status, LWPlayerStatusPaused);
    [player resumeLive];
    XCTAssertEqual(player.streams.count, 3);
    XCTAssertFalse(player.streams.lastObject.isLocalOutputSilenced);
    XCTAssertNil(player.streams.lastObject.audioHandler);
    [player stop];
}

- (void)testPanelSliderFollowsDestination {
    LWSilentPlayer *player = self.silentPlayer;
    [player requestIdentifier:@"first"];
    player.localVolume = 0.75f;
    LWPlayerPanel *panel = [[LWPlayerPanel alloc] initWithPlayer:player];
    XCTAssertNil(panel.outputs);
    panel.showOutputs = ^{};
    XCTAssertNotNil(panel.outputs);
    LWSilentOutput *output = [self connect:self.kitchen to:(LWSilentDestination *)player.airPlay];
    XCTAssertFalse(panel.volume.enabled);
    XCTAssertEqualObjects(panel.outputs.accessibilityValue, @"Kitchen");
    output.average = @0.25f;
    output.volumeChangedHandler(@{}, output.average);
    XCTAssertTrue(panel.volume.enabled);
    XCTAssertEqual(panel.volume.value, 0.25f);
    [player.airPlay returnToPhone];
    XCTAssertEqual(panel.volume.value, 0.75f);
    XCTAssertEqual(player.localVolume, 0.75f);
    [player stop];
}

// MARK: - Sheet

- (void)testSearchRunsOnlyWhileSheetIsVisible {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    [player requestIdentifier:@"first"];
    LWAirPlayViewController *page = [[LWAirPlayViewController alloc] initWithPlayer:player];
    [page loadViewIfNeeded];
    XCTAssertEqual(destination.browsers.count, 0);

    [page beginAppearanceTransition:YES animated:NO];
    [page endAppearanceTransition];
    XCTAssertEqual(destination.browsers.count, 1);
    XCTAssertEqual(destination.browsers.lastObject.starts, 1);
    [page beginAppearanceTransition:NO animated:NO];
    [page endAppearanceTransition];
    XCTAssertEqual(destination.browsers.lastObject.stops, 1);
    XCTAssertEqual(destination.search, LWAirPlaySearchIdle);
    XCTAssertNil(destination.failureHandler);
    [player stop];
}

- (void)testSpeakersCarryTheirDeviceSymbolAndProductName {
    LWAirPlayReceiver *sonos = [[LWAirPlayReceiver alloc] initWithIdentifier:@"office" name:@"Office" host:@"example.invalid" port:7000 model:@"One" manufacturer:@"Sonos"];
    LWAirPlayReceiver *mini = [[LWAirPlayReceiver alloc] initWithIdentifier:@"kitchen" name:@"Kitchen" host:@"example.invalid" port:7000 model:@"AudioAccessory5,1" manufacturer:@""];
    XCTAssertEqualObjects(sonos.symbolName, @"hifispeaker.fill");
    XCTAssertEqualObjects(mini.symbolName, @"homepod.mini.fill");
    XCTAssertNotNil([UIImage systemImageNamed:sonos.symbolName]);
    XCTAssertNotNil([UIImage systemImageNamed:mini.symbolName]);
    XCTAssertEqualObjects([sonos productNameFromResolvedNames:nil], @"Sonos One");
    XCTAssertEqualObjects([sonos productNameFromResolvedNames:@{@"office": @"SYMFONISK Bookshelf"}], @"SYMFONISK Bookshelf");
    XCTAssertEqualObjects([mini productNameFromResolvedNames:@{}], @"HomePod mini");
    XCTAssertNil([self receiver:@"Unknown"].productName);
}

- (void)testSheetShowsVolumesForConfirmedSpeakersOnly {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    LWAirPlayViewController *page = [[LWAirPlayViewController alloc] initWithPlayer:player];
    [page loadViewIfNeeded];
    [page beginAppearanceTransition:YES animated:NO];
    [page endAppearanceTransition];
    [destination.browsers.lastObject report:@[self.kitchen, self.office]];
    XCTAssertEqualObjects(page.rows.snapshot.itemIdentifiers, (@[@"phone", @"receiver:kitchen", @"receiver:office"]));
    NSArray<NSString *> *cards = page.rows.snapshot.sectionIdentifiers;
    [destination toggleReceiver:self.kitchen];
    /// Selecting a speaker must not rearrange the cards.
    XCTAssertEqualObjects(page.rows.snapshot.sectionIdentifiers, cards);
    XCTAssertFalse([page.rows.snapshot.itemIdentifiers containsObject:@"volume:kitchen"]);
    [destination.outputs.lastObject answer:nil];
    XCTAssertTrue([page.rows.snapshot.itemIdentifiers containsObject:@"volume:kitchen"]);
    XCTAssertTrue(page.groupBar.hidden);
    XCTAssertEqual(page.additionalSafeAreaInsets.bottom, 0);
    [destination toggleReceiver:self.office];
    [destination.outputs.lastObject answer:nil];
    /// The group volume stays in place while the speakers scroll, so the list keeps its space free.
    XCTAssertFalse(page.groupBar.hidden);
    XCTAssertGreaterThan(page.additionalSafeAreaInsets.bottom, 44);
    [destination toggleReceiver:self.office];
    [destination.outputs.lastObject answer:nil];
    XCTAssertTrue(page.groupBar.hidden);
    XCTAssertEqual(page.additionalSafeAreaInsets.bottom, 0);
    [page beginAppearanceTransition:NO animated:NO];
    [page endAppearanceTransition];
}

- (void)testSheetShowsConnectingAndDisconnecting {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    LWSilentPage *page = [self pageForPlayer:player];
    [destination toggleReceiver:self.kitchen];
    LWAirPlayCell *kitchen = [self cell:@"receiver:kitchen" on:page];
    XCTAssertEqualObjects(kitchen.accessibilityValue, @"Connecting…");
    XCTAssertTrue([kitchen.accessoryView isKindOfClass:UIActivityIndicatorView.class]);
    XCTAssertTrue([self cell:@"receiver:office" on:page].accessibilityTraits & UIAccessibilityTraitNotEnabled);
    XCTAssertTrue([self cell:@"phone" on:page].accessibilityTraits & UIAccessibilityTraitSelected);

    LWSilentOutput *output = destination.outputs.lastObject;
    [output answer:nil];
    XCTAssertTrue([self cell:@"receiver:kitchen" on:page].accessibilityTraits & UIAccessibilityTraitSelected);
    XCTAssertFalse([self cell:@"phone" on:page].accessibilityTraits & UIAccessibilityTraitSelected);
    [destination toggleReceiver:self.office];
    [output answer:nil];
    [destination toggleReceiver:self.office];
    XCTAssertEqualObjects([self cell:@"receiver:office" on:page].accessibilityValue, @"Disconnecting…");

    output.endedHandler();
    XCTAssertTrue([self cell:@"phone" on:page].accessibilityTraits & UIAccessibilityTraitSelected);
    XCTAssertFalse([self cell:@"receiver:kitchen" on:page].accessibilityTraits & UIAccessibilityTraitSelected);
    [page beginAppearanceTransition:NO animated:NO];
    [page endAppearanceTransition];
}

- (void)testSheetDisablesUnavailableLevels {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    LWSilentPage *page = [self pageForPlayer:player];
    LWSilentOutput *output = [self connect:self.kitchen to:destination];
    [destination toggleReceiver:self.office];
    [output answer:nil];
    output.levels = @{@"kitchen": @0.5f};
    output.volumeChangedHandler(output.levels, nil);
    XCTAssertTrue([self cell:@"volume:kitchen" on:page].slider.enabled);
    XCTAssertEqual([self cell:@"volume:kitchen" on:page].slider.value, 0.5f);
    for (UISlider *slider in @[[self cell:@"volume:office" on:page].slider, page.groupSlider]) {
        XCTAssertFalse(slider.enabled);
        XCTAssertEqualObjects(slider.accessibilityValue, @"Not available");
    }

    output.levels = @{@"kitchen": @0.5f, @"office": @0.25f};
    output.average = @0.375f;
    output.volumeChangedHandler(output.levels, output.average);
    XCTAssertTrue([self cell:@"volume:office" on:page].slider.enabled);
    XCTAssertTrue(page.groupSlider.enabled);
    XCTAssertEqual(page.groupSlider.value, 0.375f);
    [page beginAppearanceTransition:NO animated:NO];
    [page endAppearanceTransition];
}

- (void)testSheetNamesEveryFailure {
    LWSilentPlayer *player = self.silentPlayer;
    LWSilentDestination *destination = (LWSilentDestination *)player.airPlay;
    LWSilentPage *page = [self pageForPlayer:player];
    [destination toggleReceiver:self.kitchen];
    [destination.outputs.lastObject answer:[self error:LWAirPlayOutputErrorPairingRefused]];
    XCTAssertEqualObjects(page.messages.lastObject, self.kitchen.refusalMessage);
    [destination toggleReceiver:self.kitchen];
    [destination.outputs.lastObject answer:[self error:LWAirPlayOutputErrorUnreachable]];
    XCTAssertEqualObjects(page.messages.lastObject, self.kitchen.connectionFailureMessage);

    LWSilentOutput *output = [self connect:self.kitchen to:destination];
    [destination toggleReceiver:self.office];
    [output answer:nil];
    [destination toggleReceiver:self.office];
    [output answer:[self error:LWAirPlayOutputErrorSenderFailed]];
    XCTAssertEqualObjects(page.messages.lastObject, self.office.removalFailureMessage);
    output.endedHandler();
    XCTAssertEqual(page.messages.count, 4);
    XCTAssertTrue([page.messages.lastObject containsString:@"Kitchen"]);
    XCTAssertTrue([page.messages.lastObject containsString:@"Office"]);
    [page beginAppearanceTransition:NO animated:NO];
    [page endAppearanceTransition];
}

- (void)testDeniedAccessOffersSettings {
    LWSilentPlayer *player = self.silentPlayer;
    ((LWSilentDestination *)player.airPlay).refusal = LWAirPlayBrowserProblemDenied;
    LWAirPlayViewController *page = [[LWAirPlayViewController alloc] initWithPlayer:player];
    [page loadViewIfNeeded];
    [page beginAppearanceTransition:YES animated:NO];
    [page endAppearanceTransition];
    XCTAssertTrue([page.rows.snapshot.itemIdentifiers containsObject:@"settings"]);
    [page beginAppearanceTransition:NO animated:NO];
    [page endAppearanceTransition];
}
@end
