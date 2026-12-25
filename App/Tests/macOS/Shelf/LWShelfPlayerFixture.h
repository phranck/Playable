//
//  LWShelfPlayerFixture.h
//  The real transport with silent streams and speakers that exist nowhere.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWPrivateInterfaces.h"
#import "LWAirPlayBrowser.h"
#import "LWAirPlayReceiver.h"
#import "LWChannel.h"
#import "LWPlaybackSession_Private.h"
#import "LWPlayer.h"

NS_ASSUME_NONNULL_BEGIN

/// Neither connects nor plays. A test reports its status by hand.
@interface LWQuietStream : LWAudioStream
/// Reports sound.
- (void)arrive;
/// Reports that the sound ran dry on an open connection.
- (void)runDry;
/// Reports a broken connection.
- (void)breakOff;
@end

/// A group of speakers without any network. Its volumes are the ones it was given.
@interface LWQuietOutput : LWAirPlayOutput
/// What opening, adding and removing answer, normally `nil`.
@property (nonatomic, strong, nullable) NSError *refusal;
/// Whether requests for a volume wait for `-answer:`.
@property (nonatomic) BOOL holdsVolumes;
/// Carries out the oldest waiting request, or fails it.
- (void)answer:(nullable NSError *)error;
@end

/// The Mac player without a connection, a sound or a speaker.
@interface LWQuietPlayer : LWPlayer
/// Every stream that was opened, the newest last.
@property (nonatomic, readonly) NSArray<LWQuietStream *> *streams;
/// The stream of the newest attempt.
@property (nonatomic, readonly, nullable) LWQuietStream *lastStream;
/// Given to every new group of speakers.
@property (nonatomic, strong, nullable) NSError *refusal;
/// The group that was opened last.
@property (nonatomic, readonly, nullable) LWQuietOutput *output;
@end

/// Finds only what a test hands it.
@interface LWQuietBrowser : LWAirPlayBrowser
/// How often the search began and ended.
@property (nonatomic) NSUInteger starts, stops;
/// Why nothing can be found, normally no reason.
@property (nonatomic) LWAirPlayBrowserProblem refusal;
/// Delivers a complete set of speakers.
- (void)report:(NSArray<LWAirPlayReceiver *> *)receivers;
@end

/// A live podcast without a backend object.
FOUNDATION_EXPORT LWChannel *LWQuietPodcast(NSString *identifier);

/// Ends the broadcast of a podcast from `LWQuietPodcast`. Nothing is posted.
FOUNDATION_EXPORT void LWQuietEnd(LWChannel *podcast);

/// Puts it back on air. Nothing is posted.
FOUNDATION_EXPORT void LWQuietBegin(LWChannel *podcast);

/// A speaker with an address nobody can reach.
FOUNDATION_EXPORT LWAirPlayReceiver *LWQuietSpeaker(NSString *identifier, NSString *name);

NS_ASSUME_NONNULL_END
