//
//  LWPodcastLibrary.h
//  The podcasts and episodes this device reads from their feeds.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWEpisode.h"
#import "LWLibraryPodcast.h"

@class LWWebLoader;

NS_ASSUME_NONNULL_BEGIN

/// Posted on the main thread after podcasts or episodes have changed, with the library as the object.
FOUNDATION_EXPORT NSNotificationName const LWPodcastLibraryDidChangeNotification;

/// Posted on the main thread as soon as somebody has listened to an episode, with the library as the object.
FOUNDATION_EXPORT NSNotificationName const LWPodcastLibraryDidNoteListeningNotification;

/// The `LWEpisode` of `LWPodcastLibraryDidNoteListeningNotification` with its new position.
FOUNDATION_EXPORT NSString *const LWPodcastLibraryEpisodeKey;

/// A podcast somebody wants to follow.
@interface LWFeedReference : NSObject
@property (nonatomic, copy, readonly) NSURL *address;
/// What to call it until its feed was read, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *name;

/// @param address The address of the feed.
/// @param name    What to call it until its feed was read, or `nil`.
/// @return The reference.
- (instancetype)initWithAddress:(NSURL *)address name:(nullable NSString *)name NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// What became of the podcasts somebody wanted to follow.
@interface LWSubscribeResult : NSObject
/// How many are followed now and were not before.
@property (nonatomic, readonly) NSUInteger added;
/// How many were followed already.
@property (nonatomic, readonly) NSUInteger known;
/// Those that are no podcast or whose address is not allowed.
@property (nonatomic, copy, readonly) NSArray<LWFeedReference *> *refused;
/// The first reason for a refusal, in `LWFeedErrorDomain`, or `nil`.
@property (nonatomic, strong, readonly, nullable) NSError *error;
/// Whether the rest was called off.
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
@end

/**
 Reads feeds, keeps their episodes and knows whom the listener follows by a feed.

 Used on the main thread, where every answer arrives too. All reading, loading and storing happens elsewhere.
 A podcast is found by its permanent ID, by each ID it had before, and by the registrations named in `followRegistrations:`.
 */
@interface LWPodcastLibrary : NSObject

/// The library of this app, in its own container. It does nothing before `start`.
@property (class, nonatomic, readonly) LWPodcastLibrary *sharedLibrary;

/**
 A library in a folder of its own.

 @param folder Where the database lies.
 @param loader How feeds are loaded.
 @return The library, which is empty until the database was read.
 */
- (instancetype)initWithFolder:(NSURL *)folder loader:(LWWebLoader *)loader NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Reads feeds from now on as soon as each is due.
- (void)start;

/// Reads every feed that is due now.
- (void)refresh;

/// Ends everything and closes the database once what is being stored is stored.
- (void)close;

// MARK: - Podcasts

/// Whether the database was read. It stays `NO` as long as that fails.
@property (nonatomic, readonly, getter=isLoaded) BOOL loaded;

/// Every podcast whose feed is read, in no order. `isSubscribed` tells whom the listener follows by the feed itself.
@property (nonatomic, copy, readonly) NSArray<LWLibraryPodcast *> *podcasts;

/// @param identifier Any ID of the podcast.
/// @return The podcast, or `nil`.
- (nullable LWLibraryPodcast *)podcastWithID:(NSString *)identifier;

/**
 The permanent ID of a live podcast whose feed is or was read here, whether anybody follows it or not.

 @param registration The ID of the registration.
 @param feed         The address the registration names, or `nil`.
 @return The ID, or `nil` for a podcast this device has never read.
 */
- (nullable NSString *)identifierOfRegistration:(NSString *)registration feed:(nullable NSURL *)feed;

/**
 Follows podcasts by their feeds.

 Each feed is read first. One whose server does not answer is followed all the same and tried again later.

 @param feeds      The podcasts.
 @param progress   Receives how many are done, or `nil`.
 @param completion Called once, also after it was called off.
 @return Calls off what is not done yet.
 */
- (dispatch_block_t)subscribeToFeeds:(NSArray<LWFeedReference *> *)feeds progress:(void (^_Nullable)(NSUInteger done))progress
                          completion:(void (^_Nullable)(LWSubscribeResult *result))completion;

/// Stops following a podcast. Its episodes stay on this device.
/// @param identifier Any ID of the podcast.
- (void)unsubscribe:(NSString *)identifier;

/// Reads the feeds of podcasts the listener follows through the Podlive account as well.
/// @param feeds The addresses by the IDs of the registrations. All others are left out from now on.
- (void)followRegistrations:(NSDictionary<NSString *, NSURL *> *)feeds;

/// The file with the episodes of before that could not be read and was put aside, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSURL *damagedFile;

/// Whether a newer version of the app has made the database. It stays untouched, and until an update nothing of it is seen here.
@property (nonatomic, readonly, getter=isNewer) BOOL newer;

/// The listener knows about `damagedFile`.
- (void)forgetDamagedFile;

// MARK: - Episodes

/// @param identifier Any ID of a podcast.
/// @param completion Receives all its episodes without their descriptions, the latest first.
- (void)loadEpisodesOfPodcast:(NSString *)identifier completion:(void (^)(NSArray<LWEpisode *> *episodes))completion;

/// @param date       The earliest date.
/// @param limit      The most episodes.
/// @param completion Receives the latest episodes of all podcasts nobody has heard yet, without their descriptions, the latest first. Those without a date are left out.
- (void)loadEpisodesSince:(NSDate *)date limit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *episodes))completion;

/// @param number     The number of an episode.
/// @param completion Receives everything about it, or `nil`.
- (void)loadEpisode:(int64_t)number completion:(void (^)(LWEpisode *_Nullable episode))completion;

/**
 Finds the chapters of an episode, in the feed itself or in the file it names.

 @param number     The number of the episode.
 @param completion Receives the chapters in their order. Empty where there is none and where the file cannot be loaded.
 */
- (void)loadChaptersOfEpisode:(int64_t)number completion:(void (^)(NSArray<LWEpisodeChapter *> *chapters))completion;

/// @param limit      The most episodes.
/// @param completion Receives those that were started and not finished, without their descriptions, the one heard last first.
- (void)loadStartedEpisodesWithLimit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *episodes))completion;

/**
 Notes how far an episode was played, by the rule of `-[LWEpisode takePosition:length:]`.

 @param position Where it stopped, in seconds.
 @param length   Its measured length in seconds, or 0 where it is unknown.
 @param episode  The episode, which is changed as well.
 */
- (void)notePosition:(NSTimeInterval)position length:(NSTimeInterval)length ofEpisode:(LWEpisode *)episode;

/**
 Brings an episode that was loaded a while ago to what was noted last.

 Lists and sheets keep episodes of their own, so whoever plays one asks here where it goes on.

 @param episode The episode, which is changed.
 */
- (void)refreshListeningOf:(LWEpisode *)episode;

/// Waits until everything noted so far is stored. Only for the end of the app.
- (void)finishStoring;

/// @param text       What the listener wrote. Every word is the beginning of one in the title, the names or the description.
/// @param limit      The most episodes.
/// @param completion Receives the episodes without their descriptions, the best match first.
- (void)findEpisodes:(NSString *)text limit:(NSUInteger)limit completion:(void (^)(NSArray<LWEpisode *> *episodes))completion;

@end

NS_ASSUME_NONNULL_END
