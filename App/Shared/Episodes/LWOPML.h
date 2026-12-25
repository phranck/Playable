//
//  LWOPML.h
//  Subscriptions as a file that every podcast app understands.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One podcast in an OPML file.
@interface LWOPMLEntry : NSObject
/// The name on a single line, or empty.
@property (nonatomic, copy, readonly) NSString *name;
/// The address of the feed, or `nil` for a podcast that has none or a forbidden one.
@property (nonatomic, copy, readonly, nullable) NSURL *feed;
@property (nonatomic, copy, readonly, nullable) NSURL *website;

/// @param name    The name.
/// @param feed    The address of the feed, or `nil`.
/// @param website The page of the podcast, or `nil`.
/// @return The entry.
- (instancetype)initWithName:(NSString *)name feed:(nullable NSURL *)feed website:(nullable NSURL *)website NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;
@end

/// The largest OPML file that is read, in bytes, and the most podcasts in one.
FOUNDATION_EXPORT const NSUInteger LWOPMLLargestSize, LWOPMLMostEntries;

/**
 Reads an OPML file that somebody else has written. Works on any thread and never uses the network.

 Folders do not count, only what is in them. A document with entities of its own is refused, and so is one that breaks off,
 because nobody could tell what is missing.

 @param data  The whole file.
 @param error `LWFeedErrorNoPodcast` or `LWFeedErrorTooLarge` in `LWFeedErrorDomain`.
 @return The podcasts in their order, each feed once, or `nil`.
 */
FOUNDATION_EXPORT NSArray<LWOPMLEntry *> *_Nullable LWOPMLEntries(NSData *data, NSError **error);

/**
 Writes an OPML file.

 @param entries The podcasts. One without a feed becomes a link to its page.
 @param title   The title of the file.
 @return The file in OPML 2.0.
 */
FOUNDATION_EXPORT NSData *LWOPMLData(NSArray<LWOPMLEntry *> *entries, NSString *title);

NS_ASSUME_NONNULL_END
