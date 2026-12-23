//
//  Created by Frank Gregor on 21/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import ParseCore;

typedef NS_ENUM(NSInteger, LWChannelState) {
    LWChannelStateUndefined = -1,
    LWChannelStatePreshow   = 0,
    LWChannelStateLive      = 1,
    LWChannelStatePostShow  = 2,
    LWChannelStateOffline   = 3,
    LWChannelStateOnline    = 4,
    LWChannelStateBreak     = 5,
    LWChannelStateTest      = 6
};

typedef NS_ENUM(NSInteger, LWStreamingBackend) {
    LWStreamingBackendUndefined  = -1,
    LWStreamingBackendStudioLink = 0
};

/**
 Tells whether a state means that there is or soon will be something to hear.
 @param state Any broadcast state.
 @returns `NO` for offline, online and undefined.
 */
FOUNDATION_EXPORT BOOL LWChannelStateIsOnAir(LWChannelState state);

@interface LWChannel : NSObject <NSCopying>

+ (nullable instancetype)channelWithObject:(__kindof PFObject*_Nullable)inParseObject;
- (nullable instancetype)initWithObject:(__kindof PFObject*_Nullable)inParseObject NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)init NS_UNAVAILABLE;

/// The manager adopts the latest successful result on the main queue. Cover loaders can read it in the background.
@property (atomic, readonly) PFObject *_Nonnull parseObject;

/**
 Takes up a newer copy of the same podcast, as a fetch brings it.

 The channel manager keeps one channel per podcast for as long as the app runs and hands every fetch to it
 this way. Whatever was given the channel earlier, a grid item or the player, then reads what was fetched
 last, and a listener count the live connection writes into it reaches all of them.

 @param object The fetched object, carrying this channel's own objectId.
 */
- (void)adoptObject:(PFObject *_Nonnull)object;

// MARK: - Model Properties
@property (nonnull, nonatomic, readonly) NSString *channelId;
@property (nullable, nonatomic, readonly) NSString *creator;
@property (nullable, nonatomic, readonly) NSString *name;
@property (nullable, nonatomic, readonly) NSString *email;
@property (nullable, nonatomic, readonly) NSString *channelDescription;
@property (nullable, nonatomic, readonly) NSString *twitterUsername;
@property (nullable, nonatomic, readonly) NSURL *coverartThumbnail200URL;

/// Podlive's copy of the cover as StudioLink holds it, at full size and in its own format.
@property (nullable, nonatomic, readonly) NSURL *coverartURL;

/// The podcast's own feed, as StudioLink passes it on. The cover is read from it first, in LWImageCache.m.
@property (nullable, nonatomic, readonly) NSURL *feedURL;
@property (nullable, nonatomic, readonly) NSURL *streamURL;
@property (nullable, nonatomic, readonly) NSURL *websiteURL;
@property (nullable, nonatomic, readonly) NSURL *chatURL;
@property (nonatomic, readonly) LWChannelState state;
@property (nonatomic, readonly) LWStreamingBackend streamingBackend;
@property (nonatomic, assign) NSInteger listenerCount;
@property (nonatomic, assign) NSInteger followerCount;
@property (nonatomic, readonly) BOOL isEnabled;

/**
 When this podcast was last active, as the server recorded it or as this app saw its broadcast end.

 The later of the two counts, because a broadcast that just ended can arrive before the server's date does.
 `nil` when neither is known. For several registrations it is the latest date of any of them. Use on the main queue.
 */
@property (nullable, nonatomic, readonly) NSDate *lastActivityAt;

/**
 Remembers the end of a broadcast for `lastActivityAt`. An earlier date than the known one changes nothing.
 @param date Time of the change on the server, or `nil` for now.
 */
- (void)broadcastEndedAt:(nullable NSDate *)date;

/**
 Reads a point in time from a Parse field or a LiveQuery event.
 @param value `NSDate`, ISO 8601 text, the `{"__type": "Date", "iso": ...}` form, or anything else.
 @returns The date, or `nil` when the value holds none.
 */
+ (nullable NSDate *)dateForFieldValue:(nullable id)value;

// MARK: - Computed Properties
@property (nullable, nonatomic, readonly) NSURL *twitterURL;
@property (nonatomic, readonly) BOOL isLive;

// MARK: - Registrations of One Podcast

/// Every registration behind this podcast. A plain channel is its own and only one, see `LWPodcastCard`.
@property (nonnull, nonatomic, readonly) NSArray<LWChannel *> *members;

/// The registration with the most followers. It supplies name, text and artwork, and a follow is stored under it.
@property (nonnull, nonatomic, readonly) LWChannel *leader;

/// The registration to listen to, which is the one on air or else the most recently active one.
@property (nonnull, nonatomic, readonly) LWChannel *playbackChannel;

/**
 Finds the registration an identifier names. Links, notifications and a running stream can carry any of them.
 @param channelId Identifier of a registration, or `nil`.
 @returns The member of this podcast, or `nil` when the identifier belongs to another one.
 */
- (nullable LWChannel *)memberWithId:(nullable NSString *)channelId;

/**
 Tells whether a listener follows this podcast. One followed registration is enough.
 @param channelIds Followed identifiers, or `nil` for none.
 @returns `YES` when any registration is among them.
 */
- (BOOL)isFollowedInChannelIds:(nullable NSSet<NSString *> *)channelIds;

@end



// The Parse class the channels live in, and the key its objects carry their identifier under.
FOUNDATION_EXPORT NSString *_Nonnull const kLWChannelClassName;
FOUNDATION_EXPORT NSString *_Nonnull const kLWChannelObjectIdKey;

FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldCoverart;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldCoverartThumbnail200;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldRssFeedUrl;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldCreator;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldName;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldEmail;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldDescription;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldStreamUrl;
/// Time of the latest change on the server. Only a LiveQuery event carries it under this key, as text.
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldUpdatedAt;
/// Time of the latest broadcast. Absent for a podcast that was never on air.
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldLastActivityAt;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldState;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldStreamingBackend;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldWebsiteUrl;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldChatUrl;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldListenerCount;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldFollowerCount;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldTwitterUsername;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldIsEnabled;
