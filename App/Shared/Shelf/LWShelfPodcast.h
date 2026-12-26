//
//  LWShelfPodcast.h
//  What the shelf knows about one podcast.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Where a podcast stands with its broadcast.
typedef NS_ENUM(NSInteger, LWShelfBroadcast) {
    /// Nothing is on.
    LWShelfBroadcastNone,
    /// The broadcast is about to start.
    LWShelfBroadcastSoon,
    /// The broadcast is running.
    LWShelfBroadcastLive,
    /// The broadcast has stopped for a moment.
    LWShelfBroadcastBreak,
    /// The broadcast is over but still transmitting.
    LWShelfBroadcastEnding
};

/**
 Tells whether a broadcast can be listened to in full, which gives the book its button and its moving bars.

 @param broadcast Any stage of a broadcast.
 @return `YES` whilst it is live or fading out.
 */
FOUNDATION_EXPORT BOOL LWShelfBroadcastIsAudible(LWShelfBroadcast broadcast);

/// One podcast at one moment. The shelf compares these values and never reads the catalog itself.
@interface LWShelfPodcast : NSObject

/// The permanent ID of the podcast.
@property (nonatomic, copy, readonly) NSString *identifier;

/**
 The permanent ID of the podcast that its book is computed from. It is `identifier` until something else is set.

 A live podcast is found by its registration, but its book follows from its feed, as everywhere else.
 */
@property (nonatomic, copy) NSString *bookID;

/// The name of the podcast, never changed for display.
@property (nonatomic, copy, readonly) NSString *name;

/// The description printed on the front. Empty where the podcast has none.
@property (nonatomic, copy) NSString *text;

/// Who makes the podcast. Empty where nobody is named.
@property (nonatomic, copy) NSString *creator;

/// How many listeners follow the podcast.
@property (nonatomic) NSInteger followers;

/// How many hear the current broadcast. `0` whilst nothing is on or nobody knows.
@property (nonatomic) NSInteger listeners;

/// The language the catalog names, such as `en` or `de-AT`, or `nil` where it names none.
@property (nonatomic, copy, nullable) NSString *language;

/// Tells one cover of the podcast from another, or `nil` where nobody knows. A new cover has a new key.
@property (nonatomic, copy, nullable) NSString *coverKey;

/// Whether the listener follows the podcast.
@property (nonatomic, getter=isSubscribed) BOOL subscribed;

/// Whether the listener keeps the podcast in the shelf.
@property (nonatomic, getter=isPinned) BOOL pinned;

/// Where the podcast stands with its broadcast.
@property (nonatomic) LWShelfBroadcast broadcast;

/// Since when the current broadcast runs, or `nil` where nobody knows.
@property (nonatomic, copy, nullable) NSDate *liveSince;

/// The last time the podcast was on air, or `nil` where nobody knows.
@property (nonatomic, copy, nullable) NSDate *lastActivity;

/// Whether its feed is read here, so its front lists the episodes. There may be none yet.
@property (nonatomic) BOOL hasEpisodes;

/// How many of its latest episodes nobody has heard yet.
@property (nonatomic) NSUInteger newEpisodes;

/// The title of the latest one of them, or `nil` without one.
@property (nonatomic, copy, nullable) NSString *latestTitle;

/// When its latest episode was published, or `nil` where nobody knows.
@property (nonatomic, copy, nullable) NSDate *latestEpisode;

/// When its feed was read last, but only where that has failed for longer than a day. Else `nil`.
@property (nonatomic, copy, nullable) NSDate *staleSince;

/// The page of the podcast, or `nil` where it has none. Like the two below it only takes `http` and `https`, and any other address leaves `nil`.
@property (nonatomic, copy, nullable) NSURL *website;

/// Where its listeners write during a broadcast, or `nil` where it has no such place.
@property (nonatomic, copy, nullable) NSURL *chat;

/// Its profile on Twitter, or `nil` where it has none.
@property (nonatomic, copy, nullable) NSURL *twitter;

/**
 A quiet podcast that nobody follows. Everything else is set afterwards.

 @param identifier The permanent ID of the podcast.
 @param name       The name of the podcast.
 @return The podcast.
 */
- (instancetype)initWithIdentifier:(NSString *)identifier name:(NSString *)name NS_DESIGNATED_INITIALIZER;

/// Not available, because a podcast without an ID has no book.
- (instancetype)init NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
