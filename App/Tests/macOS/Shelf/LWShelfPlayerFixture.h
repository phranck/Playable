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
#import "LWEpisode.h"
#import "LWLibraryPodcast.h"
#import "LWPodcastLibrary.h"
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

/// An episode that neither loads nor plays. A test moves it by hand.
@interface LWQuietEpisodeStream : LWEpisodeStream
/// Where it is heard.
@property (nonatomic) NSTimeInterval place;
/// Its measured length.
@property (nonatomic) NSTimeInterval measured;
/// What its file only lets guess of its length.
@property (nonatomic) NSTimeInterval guessed;
/// What was asked of it, in this order: `play`, `pause`, `stop`, or the target of a jump.
@property (nonatomic, readonly) NSMutableArray<NSString *> *calls;
/// Reports sound.
- (void)arrive;
/// Reports a broken connection.
- (void)breakOff;
/// Plays its last sound.
- (void)finish;
@end

/// Remembers what it is told instead of storing it.
@interface LWQuietLibrary : LWPodcastLibrary
/// Every position that was noted, the latest last.
@property (nonatomic, readonly) NSMutableArray<NSNumber *> *noted;
/// The only podcast it knows, whatever is asked for, or `nil`.
@property (nonatomic, strong, nullable) LWLibraryPodcast *podcast;
/// The chapters of every episode, delivered at once.
@property (nonatomic, copy, nullable) NSArray<LWEpisodeChapter *> *chapters;
- (instancetype)init;
@end

/// A group of speakers without any network. Its volumes are the ones it was given.
@interface LWQuietOutput : LWAirPlayOutput
/// What opening, adding and removing answer, normally `nil`.
@property (nonatomic, strong, nullable) NSError *refusal;
/// Whether opening never comes to an end.
@property (nonatomic) BOOL staysBusy;
/// Speakers that have not said how loud they are.
@property (nonatomic, copy, nullable) NSSet<NSString *> *silentSpeakers;
/// Whether requests for a volume wait for `-answer:`.
@property (nonatomic) BOOL holdsVolumes;
/// For every time the waiting audio was thrown away, whether the group was muted then.
@property (nonatomic, readonly) NSMutableArray<NSNumber *> *discards;
/// Carries out the oldest waiting request, or fails it.
- (void)answer:(nullable NSError *)error;
@end

/// The Mac player without a connection, a sound or a speaker.
@interface LWQuietPlayer : LWPlayer
/// Every stream that was opened, the newest last.
@property (nonatomic, readonly) NSArray<LWQuietStream *> *streams;
/// The stream of the newest attempt.
@property (nonatomic, readonly, nullable) LWQuietStream *lastStream;
/// The stream of the episode that was opened last.
@property (nonatomic, readonly, nullable) LWQuietEpisodeStream *lastEpisodeStream;
/// How many streams of episodes were opened.
@property (nonatomic, readonly) NSUInteger episodeStreams;
/// Given to every new group of speakers.
@property (nonatomic, strong, nullable) NSError *refusal;
/// Given to every new group of speakers.
@property (nonatomic, copy, nullable) NSSet<NSString *> *silentSpeakers;
/// Whether every new group of speakers goes on connecting.
@property (nonatomic) BOOL connectsForever;
/// The group that was opened last.
@property (nonatomic, readonly, nullable) LWQuietOutput *output;
@end

/// Finds only what a test hands it.
@interface LWQuietBrowser : LWAirPlayBrowser
/// How often the search began and ended.
@property (nonatomic) NSUInteger starts, stops;
/// Why nothing can be found, normally no reason.
@property (nonatomic) LWAirPlayBrowserProblem refusal;
/// The product names the network told later.
@property (nonatomic, copy, nullable) NSDictionary<NSString *, NSString *> *resolvedNames;
/// Delivers a complete set of speakers.
- (void)report:(NSArray<LWAirPlayReceiver *> *)receivers;
@end

/// A live podcast without a backend object.
FOUNDATION_EXPORT LWChannel *LWQuietPodcast(NSString *identifier);

/// Gives a podcast from `LWQuietPodcast` an address for its chat, or takes it away. Nothing is posted.
FOUNDATION_EXPORT void LWQuietChat(LWChannel *podcast, NSString *_Nullable address);

/// Chapters that begin at these seconds and are named "Chapter 1" and so on.
FOUNDATION_EXPORT NSArray<LWEpisodeChapter *> *LWQuietChapters(NSArray<NSNumber *> *starts);

/// An episode of 1,000 seconds.
FOUNDATION_EXPORT LWEpisode *LWQuietEpisode(int64_t number);

/// Ends the broadcast of a podcast from `LWQuietPodcast`. Nothing is posted.
FOUNDATION_EXPORT void LWQuietEnd(LWChannel *podcast);

/// Puts it back on air. Nothing is posted.
FOUNDATION_EXPORT void LWQuietBegin(LWChannel *podcast);

/// A speaker with an address nobody can reach.
FOUNDATION_EXPORT LWAirPlayReceiver *LWQuietSpeaker(NSString *identifier, NSString *name);

NS_ASSUME_NONNULL_END
