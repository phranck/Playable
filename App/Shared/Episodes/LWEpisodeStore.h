//
//  LWEpisodeStore.h
//  Podcasts and episodes on this device.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWEpisode.h"
#import "LWFeed.h"
#import "LWLibraryPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/// What is needed to ask for a feed again.
@interface LWFeedState : NSObject
/// The address the podcast is followed by. It is always asked first.
@property (nonatomic, copy) NSURL *feed;
/// Where the feed was read instead after it moved for good, or `nil`.
@property (nonatomic, copy, nullable) NSURL *moved;
/// Whether only `moved` still answers.
@property (nonatomic, getter=isAway) BOOL away;
/// Where the feed was read, which is what the marks below belong to.
@property (nonatomic, readonly) NSURL *place;
@property (nonatomic, copy, nullable) NSString *etag, *modified;
/// A hash of the last file, for servers that always send all of it.
@property (nonatomic, copy, nullable) NSData *digest;
@end

/**
 The database of `LWPodcastLibrary`. Belongs to one queue at a time.

 Nothing from a feed ever deletes an episode. A damaged file is put aside under another name, and an empty one takes its place.
 */
@interface LWEpisodeStore : NSObject

/// Every migration ever published. A new one is added at the end, and none is ever changed.
@property (class, nonatomic, readonly) NSArray<NSString *> *migrations;

/**
 Opens the database or creates it.

 @param folder Where it lies. Created where it is missing.
 @return The store. Without a database it is empty and refuses every change.
 */
- (instancetype)initWithFolder:(NSURL *)folder NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Whether there is a database.
@property (nonatomic, readonly, getter=isOpen) BOOL open;

/// Whether a newer version of the app has made the database. It stays where it is, and nothing is read or changed.
@property (nonatomic, readonly, getter=isNewer) BOOL newer;

/// Whether the database was read and has never known a podcast. One that was left is still known.
@property (nonatomic, readonly, getter=isEmpty) BOOL empty;

/// The damaged file that was put aside since the last question, or `nil`. Asking forgets it.
- (nullable NSURL *)takeFileSetAside;

/// Puts a database aside that turned out to be damaged. An empty one takes its place.
/// @return Whether anything had to be done.
- (BOOL)replaceIfDamaged;

/**
 Follows podcasts again after their database was lost, all of them or none.

 @param podcasts Each with its ID, feed, name and possibly where the feed moved to.
 @return `NO` after a failure.
 */
- (BOOL)restorePodcasts:(NSArray<LWLibraryPodcast *> *)podcasts;

- (void)close;

// MARK: - Podcasts

/// Every podcast that is followed by its feed or through the Podlive account, in no order, or `nil` where they cannot be read.
- (nullable NSArray<LWLibraryPodcast *> *)podcasts;

/// The present ID by every former ID and every registration.
- (NSDictionary<NSString *, NSString *> *)otherNames;

/// The present ID by the `LWFeedKey` of every feed that is or was read here, followed or not.
- (NSDictionary<NSString *, NSString *> *)feedOwners;

/**
 Follows a feed. One that is known by this address is not added again.

 @param feed Its address.
 @param name How to call it until it was read, or `nil`.
 @param isAdded Receives whether the listener did not follow it before, or `NULL`.
 @return The ID of the podcast, or `nil` after a failure.
 */
- (nullable NSString *)subscribeToFeed:(NSURL *)feed name:(nullable NSString *)name added:(nullable BOOL *)isAdded;

/// Stops following a podcast. Its episodes stay.
/// @param identifier The ID of the podcast.
- (void)unsubscribe:(NSString *)identifier;

/// Reads the feeds of these podcasts as well, and of no other one that is followed through the Podlive account.
/// @param feeds The address of the feed by the registration.
- (void)followRegistrations:(NSDictionary<NSString *, NSURL *> *)feeds;

/// @param date A moment.
/// @return The IDs of the podcasts whose feeds are due then, the one that waits longest first.
- (NSArray<NSString *> *)podcastsDueAt:(NSDate *)date;

/// @param identifier The present or a former ID.
/// @return What is needed to ask again, or `nil` for an unknown podcast.
- (nullable LWFeedState *)stateOfFeed:(NSString *)identifier;

// MARK: - What a feed brought

/**
 Keeps a feed.

 New episodes are added, changed ones are brought up to date, and those the feed no longer names stay without being listed.
 The podcast takes the first ID its feed names, unless another one here has it. Two podcasts never become one.

 @param feed       The feed.
 @param identifier The podcast it was read for.
 @param state      The address to ask from now on, with what is needed for it.
 @param date       When the feed is due again.
 @return The ID the podcast has now, or `nil` after a failure that changed nothing.
 */
- (nullable NSString *)keepFeed:(LWFeed *)feed ofPodcast:(NSString *)identifier state:(LWFeedState *)state nextAt:(NSDate *)date;

/// Notes that a feed is as it was.
/// @param identifier The podcast.
/// @param state      The address to ask from now on, with what is needed for it.
/// @param date       When the feed is due again.
- (void)noteUnchanged:(NSString *)identifier state:(LWFeedState *)state nextAt:(NSDate *)date;

/// Notes that a feed could not be read, and asks for it later the more often that happened.
/// @param identifier The podcast.
/// @param date       When it happened.
- (void)noteFailure:(NSString *)identifier at:(NSDate *)date;

// MARK: - Episodes

/// @param identifier The present or a former ID of a podcast.
/// @return All its episodes without their descriptions, the latest first.
- (NSArray<LWEpisode *> *)episodesOfPodcast:(NSString *)identifier;

/// @param date  The earliest date.
/// @param limit The most episodes.
/// @return The latest episodes of all followed podcasts nobody has heard yet, without their descriptions, the latest first. Those without a date are left out.
- (NSArray<LWEpisode *> *)episodesSince:(NSDate *)date limit:(NSUInteger)limit;

/// @param limit The most episodes.
/// @return Those of all followed podcasts that were started and not finished, without their descriptions, the one heard last first.
- (NSArray<LWEpisode *> *)startedEpisodesWithLimit:(NSUInteger)limit;

/**
 Keeps how far an episode was heard.

 @param episode Its number, position, length and whether it was heard count.
 @param date    When it was listened to.
 @return `NO` for an unknown episode or after a failure.
 */
- (BOOL)keepListeningOf:(LWEpisode *)episode at:(NSDate *)date;

/// @param number The number of an episode.
/// @return Everything about it, or `nil`.
- (nullable LWEpisode *)episodeWithNumber:(int64_t)number;

/// @param text  What the listener wrote. Every word is the beginning of one in the title, the names or the description.
/// @param limit The most episodes.
/// @return The episodes of all followed podcasts without their descriptions, the best match first.
- (NSArray<LWEpisode *> *)episodesMatching:(NSString *)text limit:(NSUInteger)limit;

@end

/// How long a feed is left alone after it was read, in seconds.
FOUNDATION_EXPORT const NSTimeInterval LWFeedInterval;

NS_ASSUME_NONNULL_END
