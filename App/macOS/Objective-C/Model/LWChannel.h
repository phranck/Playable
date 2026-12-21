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

@interface LWChannel : NSObject <NSCopying>

+ (nullable instancetype)channelWithObject:(__kindof PFObject*_Nullable)inParseObject;
- (nullable instancetype)initWithObject:(__kindof PFObject*_Nullable)inParseObject NS_DESIGNATED_INITIALIZER;
- (nullable instancetype)init NS_UNAVAILABLE;

/// What was fetched for this podcast last. Atomic, because a fetch hands over the next one off the main
/// thread while the interface reads this one on it.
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

// MARK: - Computed Properties
@property (nullable, nonatomic, readonly) NSURL *twitterURL;
@property (nonatomic, readonly) BOOL isLive;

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
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldState;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldStreamingBackend;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldWebsiteUrl;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldChatUrl;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldListenerCount;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldFollowerCount;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldTwitterUsername;
FOUNDATION_EXPORT NSString *_Nonnull const LWChannelFieldIsEnabled;
