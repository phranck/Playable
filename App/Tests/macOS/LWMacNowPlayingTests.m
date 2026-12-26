//
//  LWMacNowPlayingTests.m
//  What Control Center, media keys and headphones see of the Mac player.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import <MediaPlayer/MPMediaItem.h>
#import <objc/message.h>

#import "LWPrivateInterfaces.h"
#import "LWChannel.h"
#import "LWPodcastCard.h"
#import "LWNowPlayingCoverLoader.h"
#import "LWNowPlayingOutput.h"
#import "LWPlaybackSession_Private.h"
#import "LWPlayer+NowPlaying.h"
#import "LWShelfPlayerFixture.h"

/// Never resolved, because the stream double opens no connection.
static NSString *const LWFixtureStream = @"https://example.invalid/live.mp3";

/// Takes the place of the system centers, so a test never becomes the Mac's playing app.
@interface LWRecordingOutput : NSObject <LWNowPlayingOutput>
@property (nonatomic, copy) LWRemoteHandler commandHandler;
@property (nonatomic, copy) LWSeekHandler seekHandler;
/// How often an item was handed over.
@property (nonatomic) NSUInteger publications;
@property (nonatomic) LWRemoteCommands enabledCommands;
@property (nonatomic, copy) NSDictionary<NSString *, id> *nowPlayingInfo;
@property (nonatomic) MPNowPlayingPlaybackState playbackState;
@end
@implementation LWRecordingOutput
- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    _nowPlayingInfo = info.copy;
    self.publications++;
}
@end

/// A podcast without a Parse object or any cover address.
@interface LWFixtureChannel : LWChannel
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *artist;
/// Off air unless a test says otherwise.
@property (nonatomic) LWChannelState broadcast;
@end
@implementation LWFixtureChannel
- (NSString *)channelId { return self.identifier; }
- (NSString *)name { return self.identifier; }
- (NSString *)creator { return self.artist; }
- (LWChannelState)state { return self.broadcast; }
- (NSURL *)streamURL { return [NSURL URLWithString:LWFixtureStream]; }
- (NSURL *)feedURL { return nil; }
- (NSURL *)coverartURL { return nil; }
- (NSURL *)coverartThumbnail200URL { return nil; }
@end

/// Neither plays nor connects. A test reports its status by hand.
@interface LWSilentStream : LWAudioStream
@end
@implementation LWSilentStream
- (void)play {}
- (void)stop {}
@end

/// The real Mac transport on silent streams.
@interface LWSilentPlayer : LWPlayer
@end
@implementation LWSilentPlayer
/// Skips the singleton's setup, which opens the user's file of AirPlay volumes.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
- (instancetype)init {
    struct objc_super session = { self, LWPlaybackSession.class };
    return ((id (*)(struct objc_super *, SEL))objc_msgSendSuper)(&session, @selector(init));
}
#pragma clang diagnostic pop
- (LWAudioStream *)streamForURL:(NSURL *)url { return [[LWSilentStream alloc] initWithURL:url]; }
- (LWEpisodeStream *)streamForEpisode:(LWEpisode *)episode position:(NSTimeInterval)position {
    LWQuietEpisodeStream *stream = [[LWQuietEpisodeStream alloc] initWithURL:episode.audio position:position loader:LWEpisodeStream.sharedLoader];
    stream.measured = 1000;
    return stream;
}
@end

/// Closes the player on a failure, as the window's player controller does.
@interface LWClosingDelegate : NSObject <LWPlayerDelegate>
@property (nonatomic, weak) LWPlayer *player;
@end
@implementation LWClosingDelegate
- (void)playerCurrentPlayingTime:(NSTimeInterval)playingTime {}
- (void)playerDidFailWithError:(NSError *)error { [self.player stop]; }
@end

/// Holds every delivery back until the test hands it over.
@interface LWHeldCovers : NSObject <LWNowPlayingCovers>
@property (nonatomic, readonly) NSMutableArray<void (^)(MPMediaItemArtwork *)> *deliveries;
@end
@implementation LWHeldCovers
- (instancetype)init {
    self = [super init];
    _deliveries = NSMutableArray.new;
    return self;
}
- (NSArray *)coverSourcesForChannel:(LWChannel *)channel { return @[channel.channelId]; }
- (NSArray *)coverSourcesForEpisode:(LWEpisode *)episode ofPodcast:(LWLibraryPodcast *)podcast { return @[episode.guid]; }
- (MPMediaItemArtwork *)cachedArtworkForSource:(id)source { return nil; }
- (id<LWNowPlayingCoverRequest>)loadArtworkForSource:(id)source revision:(NSUInteger)revision
                                          completion:(void (^)(MPMediaItemArtwork *))completion {
    [self.deliveries addObject:[completion copy]];
    return nil;
}
@end

/// `LWImageCache.m`
@interface NSImage (NowPlayingTesting)
+ (NSString *)coverKeyOfChannel:(LWChannel *)channel decodedAt:(CGFloat)pixelEdge;
@end

@interface LWMacNowPlayingTests : XCTestCase
@property (nonatomic, strong) LWSilentPlayer *player;
@property (nonatomic, strong) LWRecordingOutput *output;
@property (nonatomic, strong) LWHeldCovers *covers;
@property (nonatomic, strong) LWNowPlaying *binding;
@end

@implementation LWMacNowPlayingTests

- (void)setUp {
    self.player = LWSilentPlayer.new;
    self.output = LWRecordingOutput.new;
    self.covers = LWHeldCovers.new;
    self.binding = [[LWNowPlaying alloc] initWithPlayer:self.player output:self.output loader:self.covers];
}

- (void)tearDown {
    [self.player stop];
    self.binding = nil;
}

// MARK: - Helpers

- (LWFixtureChannel *)podcast {
    LWFixtureChannel *channel = [[LWFixtureChannel alloc] initWithObject:nil];
    channel.identifier = NSUUID.UUID.UUIDString;
    channel.artist = NSUUID.UUID.UUIDString;
    return channel;
}

- (void)report:(LWAudioStreamStatus)status {
    self.player.stream.statusHandler(status, nil);
}

- (LWFixtureChannel *)playPodcast {
    LWFixtureChannel *channel = [self podcast];
    [self.player setupPlayerWithChannel:channel];
    [self report:LWAudioStreamStatusPlaying];
    return channel;
}

- (MPMediaItemArtwork *)artwork {
    return [[MPMediaItemArtwork alloc] initWithBoundsSize:CGSizeMake(8, 8) requestHandler:^NSImage *(CGSize size) {
        return NSImage.new;
    }];
}

- (void)assertState:(MPNowPlayingPlaybackState)state rate:(double)rate commands:(LWRemoteCommands)commands {
    XCTAssertEqual(self.output.playbackState, state);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate], @(rate));
    XCTAssertEqual(self.output.enabledCommands, commands);
}

- (void)assertCleared {
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertNil(self.output.commandHandler);
    XCTAssertEqual(self.output.enabledCommands, 0);
    XCTAssertEqual(self.output.playbackState, MPNowPlayingPlaybackStateStopped);
}

// MARK: - What is shown

- (void)testNothingIsPublishedBeforeTheFirstPodcast {
    XCTAssertNil(self.output.nowPlayingInfo);
    XCTAssertEqual(self.output.playbackState, MPNowPlayingPlaybackStateUnknown);
}

- (void)testStateFollowsConnectingPlayingPausingAndStopping {
    LWRemoteCommands sounding = LWRemoteStop | LWRemotePause | LWRemoteToggle;
    LWRemoteCommands resting = LWRemoteStop | LWRemotePlay | LWRemoteToggle;
    LWFixtureChannel *channel = [self podcast];
    [self.player setupPlayerWithChannel:channel];
    [self assertState:MPNowPlayingPlaybackStatePlaying rate:0 commands:sounding];
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], channel.name);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyArtist], channel.creator);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyIsLiveStream], @YES);

    [self report:LWAudioStreamStatusPlaying];
    [self assertState:MPNowPlayingPlaybackStatePlaying rate:1 commands:sounding];
    [self.player togglePlayback];
    [self assertState:MPNowPlayingPlaybackStatePaused rate:0 commands:resting];
    [self.player togglePlayback];
    [self assertState:MPNowPlayingPlaybackStatePlaying rate:0 commands:sounding];
    [self.player stop];
    [self assertCleared];
}

/// Next and Previous belong to the iPhone.
- (void)testChangeOfPodcastIsRejected {
    LWFixtureChannel *channel = [self playPodcast];
    XCTAssertEqual(self.output.commandHandler(LWRemoteNext), MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual(self.output.commandHandler(LWRemotePrevious), MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual(self.player.currentChannel, channel);
    [self assertState:MPNowPlayingPlaybackStatePlaying rate:1 commands:LWRemoteStop | LWRemotePause | LWRemoteToggle];
}

- (void)testFailureWithoutWindowOffersPlayAgain {
    [self playPodcast];
    [self report:LWAudioStreamStatusFailed];
    [self assertState:MPNowPlayingPlaybackStatePaused rate:0 commands:LWRemoteStop | LWRemotePlay | LWRemoteToggle];
    XCTAssertEqual(self.output.commandHandler(LWRemotePlay), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
}

- (void)testFailureThatClosesThePlayerClearsTheItem {
    LWClosingDelegate *delegate = LWClosingDelegate.new;
    delegate.player = self.player;
    self.player.delegate = delegate;
    [self playPodcast];
    [self report:LWAudioStreamStatusFailed];
    [self assertCleared];
}

// MARK: - A podcast with several registrations

/// The podcast is started where it is on air, and paused and resumed there, whatever its other registration does.
- (void)testAPodcastPlaysTheRegistrationOnAirAndStaysWithIt {
    LWFixtureChannel *first = [self podcast], *second = [self podcast];
    second.broadcast = LWChannelStateLive;
    LWPodcastCard *card = [[LWPodcastCard alloc] initWithMembers:@[first, second] identifier:first.channelId];

    [self.player setupPlayerWithChannel:card];
    XCTAssertEqual(self.player.currentChannel, second);
    [self report:LWAudioStreamStatusPlaying];

    first.broadcast = LWChannelStateLive;
    [card membersDidChange];
    [self.player setupPlayerWithChannel:card];
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    [self.player setupPlayerWithChannel:card];
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(self.player.currentChannel, second);

    // Paused, and meanwhile the broadcast went on through the other registration alone.
    [self.player setupPlayerWithChannel:card];
    second.broadcast = LWChannelStateOffline;
    [card membersDidChange];
    [self.player setupPlayerWithChannel:card];
    XCTAssertEqual(self.player.currentChannel, first);
}

// MARK: - What the keys do

- (void)testCommandsDriveThePlayer {
    [self playPodcast];
    LWRemoteHandler press = self.output.commandHandler;
    XCTAssertEqual(press(LWRemoteToggle), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(press(LWRemoteToggle), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(press(LWRemotePause), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusPaused);
    XCTAssertEqual(press(LWRemotePlay), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(self.player.status, LWPlayerStatusWaiting);
    XCTAssertEqual(press(LWRemoteStop), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertNil(self.player.currentChannel);
    XCTAssertEqual(press(LWRemotePlay), MPRemoteCommandHandlerStatusNoActionableNowPlayingItem);
}

- (void)testCommandForThePreviousPodcastLeavesTheNextOneAlone {
    [self playPodcast];
    LWRemoteHandler late = self.output.commandHandler;
    LWFixtureChannel *next = [self playPodcast];
    XCTAssertEqual(late(LWRemoteStop), MPRemoteCommandHandlerStatusNoActionableNowPlayingItem);
    XCTAssertEqual(self.player.currentChannel, next);
}

// MARK: - Episodes

- (LWQuietEpisodeStream *)playEpisode:(int64_t)number from:(NSTimeInterval)position {
    LWEpisode *episode = LWQuietEpisode(number);
    episode.position = position;
    [self.player playEpisode:episode];
    [self report:LWAudioStreamStatusPlaying];
    return (LWQuietEpisodeStream *)self.player.stream;
}

- (void)testAnEpisodeHasATimelineAndIsNotLive {
    [self playEpisode:7 from:120];
    [self assertState:MPNowPlayingPlaybackStatePlaying rate:1
             commands:LWRemoteStop | LWRemotePause | LWRemoteToggle | LWRemoteSkipBack | LWRemoteSkipAhead | LWRemoteSeek];
    NSDictionary *info = self.output.nowPlayingInfo;
    XCTAssertEqualObjects(info[MPMediaItemPropertyTitle], @"Episode 7");
    XCTAssertEqualObjects(info[MPMediaItemPropertyPlaybackDuration], @1000);
    XCTAssertEqualObjects(info[MPNowPlayingInfoPropertyElapsedPlaybackTime], @120);
    XCTAssertEqualObjects(info[MPNowPlayingInfoPropertyIsLiveStream], @NO);
}

- (void)testABroadcastHasNoTimeline {
    [self playEpisode:7 from:120];
    [self playPodcast];
    [self assertState:MPNowPlayingPlaybackStatePlaying rate:1 commands:LWRemoteStop | LWRemotePause | LWRemoteToggle];
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyPlaybackDuration]);
    XCTAssertNil(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime]);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyIsLiveStream], @YES);
    XCTAssertEqual(self.output.seekHandler(10), MPRemoteCommandHandlerStatusCommandFailed);
    XCTAssertEqual(self.output.commandHandler(LWRemoteSkipAhead), MPRemoteCommandHandlerStatusCommandFailed);
}

- (void)testTheKeysMoveAnEpisode {
    LWQuietEpisodeStream *stream = [self playEpisode:7 from:120];
    XCTAssertEqual(self.output.commandHandler(LWRemoteSkipBack), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(stream.place, 105);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime], @105);
    XCTAssertEqual(self.output.commandHandler(LWRemoteSkipAhead), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(stream.place, 135);
    XCTAssertEqual(self.output.seekHandler(600), MPRemoteCommandHandlerStatusSuccess);
    XCTAssertEqual(stream.place, 600);
    XCTAssertEqual(self.output.commandHandler(LWRemoteToggle), MPRemoteCommandHandlerStatusSuccess);
    [self assertState:MPNowPlayingPlaybackStatePaused rate:0
             commands:LWRemoteStop | LWRemotePlay | LWRemoteToggle | LWRemoteSkipBack | LWRemoteSkipAhead | LWRemoteSeek];
    LWSeekHandler late = self.output.seekHandler;
    [self playEpisode:8 from:0];
    XCTAssertEqual(late(500), MPRemoteCommandHandlerStatusNoActionableNowPlayingItem);
}

/// The system counts on by itself, so only a jump is told again.
- (void)testTheTimelineIsNotRepeated {
    LWQuietEpisodeStream *stream = [self playEpisode:7 from:120];
    NSUInteger publications = self.output.publications;
    stream.place = 120.3;
    self.player.localVolume = 0.4F;
    XCTAssertEqual(self.output.publications, publications);
    [self.player jumpTo:300];
    XCTAssertEqual(self.output.publications, publications + 1);
}

- (void)testAnotherEpisodeBringsItsOwnCover {
    [self playEpisode:7 from:0];
    self.covers.deliveries.lastObject([self artwork]);
    XCTAssertNotNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
    [self playEpisode:8 from:0];
    XCTAssertNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
    XCTAssertEqual(self.covers.deliveries.count, 2);
}

// MARK: - Covers

- (void)testLateCoverNeverReplacesTheNextPodcastsCover {
    [self playPodcast];
    LWFixtureChannel *next = [self playPodcast];
    MPMediaItemArtwork *cover = [self artwork];
    self.covers.deliveries.lastObject(cover);
    self.covers.deliveries.firstObject([self artwork]);
    XCTAssertEqual(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork], cover);
    XCTAssertEqualObjects(self.output.nowPlayingInfo[MPMediaItemPropertyTitle], next.name);
}

- (void)testMissingCoverIsTriedAgainWithTheNextConnectionAndThenKept {
    [self playPodcast];
    XCTAssertEqual(self.covers.deliveries.count, 1);
    [self.player pause];
    XCTAssertEqual(self.covers.deliveries.count, 1);
    [self.player resume];
    XCTAssertEqual(self.covers.deliveries.count, 2);
    self.covers.deliveries.lastObject([self artwork]);
    [self.player pause];
    [self.player resume];
    XCTAssertEqual(self.covers.deliveries.count, 2);
    XCTAssertNotNil(self.output.nowPlayingInfo[MPMediaItemPropertyArtwork]);
}

- (void)testLoaderLendsTheCoverFromMemoryAndDrawsItOnAnyQueue {
    LWFixtureChannel *channel = [self podcast];
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, 16, 16, 8, 0, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGImageRef pixels = CGBitmapContextCreateImage(context);
    NSImage *cover = [[NSImage alloc] initWithCGImage:pixels size:NSZeroSize];
    CGImageRelease(pixels);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    [LWImageCache.sharedInstance keepImage:cover forKey:[NSImage coverKeyOfChannel:channel decodedAt:512]];

    LWNowPlayingCoverLoader *loader = LWNowPlayingCoverLoader.new;
    NSArray *sources = [loader coverSourcesForChannel:channel];
    XCTAssertEqualObjects(sources, [loader coverSourcesForChannel:channel]);
    XCTAssertNotEqualObjects(sources, [loader coverSourcesForChannel:[self podcast]]);

    XCTestExpectation *drawn = [self expectationWithDescription:@"cover drawn off the main thread"];
    [loader loadArtworkForSource:sources.firstObject revision:0 completion:^(MPMediaItemArtwork *artwork) {
        XCTAssertTrue(NSThread.isMainThread);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            XCTAssertEqual([artwork imageWithSize:CGSizeMake(16, 16)].size.width, 16);
            [drawn fulfill];
        });
    }];
    [self waitForExpectations:@[drawn] timeout:5];
}

- (void)testLoaderKeepsThePlaceholderToItself {
    LWNowPlayingCoverLoader *loader = LWNowPlayingCoverLoader.new;
    id source = [loader coverSourcesForChannel:[self podcast]].firstObject;
    XCTestExpectation *delivery = [self expectationWithDescription:@"no cover"];
    delivery.inverted = YES;
    [loader loadArtworkForSource:source revision:0 completion:^(MPMediaItemArtwork *artwork) { [delivery fulfill]; }];
    [self waitForExpectations:@[delivery] timeout:0.2];
}

@end
