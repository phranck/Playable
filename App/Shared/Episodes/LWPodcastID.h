//
//  LWPodcastID.h
//  The permanent ID of a podcast.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 The permanent ID as `Catalog/bindings` derives it, so a podcast has the same book everywhere.

 @param guid The `podcast:guid` of the feed, possibly absent.
 @param feed The address of the feed.
 @return The guid in lowercase, or a UUID version 5 of the address where the feed names none. `nil` without both.
 */
FOUNDATION_EXPORT NSString *_Nullable LWPodcastID(NSString *_Nullable guid, NSString *_Nullable feed);

/**
 What two spellings of one feed address have in common.

 @param feed The address of a feed.
 @return The address without its scheme and the slashes at its end, or `nil` where nothing is left.
 */
FOUNDATION_EXPORT NSString *_Nullable LWFeedKey(NSString *_Nullable feed);

NS_ASSUME_NONNULL_END
