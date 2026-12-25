//
//  LWFeed.h
//  What the feed of a podcast says.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWEpisode.h"

NS_ASSUME_NONNULL_BEGIN

/// Errors about a feed itself. The ones of the network keep their own domain.
FOUNDATION_EXPORT NSErrorDomain const LWFeedErrorDomain;

/// Why a feed cannot be used.
typedef NS_ERROR_ENUM(LWFeedErrorDomain, LWFeedErrorCode) {
    /// The address leads to something else than the feed of a podcast.
    LWFeedErrorNoPodcast = 1,
    /// The file is larger than any feed.
    LWFeedErrorTooLarge,
    /// The address is none of the web, or it leads to this device or its local network.
    LWFeedErrorForbiddenAddress,
    /// The server answered that there is nothing, for now or for good. `LWFeedErrorStatusKey` has its number.
    LWFeedErrorRefused,
    /// The podcast is no longer published at any address.
    LWFeedErrorGone
};
/// The HTTP status of a server that refused.
FOUNDATION_EXPORT NSErrorUserInfoKey const LWFeedErrorStatusKey;

/// The largest file that is read as a feed, in bytes.
FOUNDATION_EXPORT const NSUInteger LWFeedLargestSize;

/// A feed at one moment. Every text is plain and has a limited length, every address leads to the web.
@interface LWFeed : NSObject

/// The `podcast:guid` as it is written, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *guid;
/// Empty where the feed has no title.
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *text;
/// Who makes the podcast, or empty.
@property (nonatomic, copy, readonly) NSString *creator;
/// The language such as `de-AT`, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSString *language;
@property (nonatomic, copy, readonly, nullable) NSURL *website;
@property (nonatomic, copy, readonly, nullable) NSURL *cover;
/// Where the feed says it has moved to, or `nil`.
@property (nonatomic, copy, readonly, nullable) NSURL *movedTo;
/// Whether the owner does not want the podcast to be taken over by another platform.
@property (nonatomic, readonly, getter=isLocked) BOOL locked;
/// The episodes with something to listen to in the order of the feed, each only once. Without `number` and `podcastID`.
@property (nonatomic, copy, readonly) NSArray<LWEpisode *> *episodes;
/// Whether the feed was read to its end. A broken one, or one with too many episodes, says nothing about what is missing.
@property (nonatomic, readonly, getter=isComplete) BOOL complete;

/**
 Reads a feed that somebody else has written. Works on any thread and never uses the network.

 A document with entities of its own is refused, because no feed needs them. External ones stay empty. One that breaks off keeps what was read before.

 @param data    The whole file.
 @param address Where it was read from. Relative addresses belong to it.
 @param error   `LWFeedErrorNoPodcast` or `LWFeedErrorTooLarge`.
 @return The feed, or `nil`.
 */
+ (nullable instancetype)feedWithData:(NSData *)data address:(NSURL *)address error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

@end

/**
 What two addresses of one audio file have in common.

 @param audio The address of a file.
 @return Its host and path, because the rest often changes from one reading to the next.
 */
FOUNDATION_EXPORT NSString *LWAudioKey(NSURL *audio);

NS_ASSUME_NONNULL_END
