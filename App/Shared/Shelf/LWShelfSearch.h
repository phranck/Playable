//
//  LWShelfSearch.h
//  Finds podcasts by a few typed letters.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Searches the names and the creators of podcasts.

 Everything that can be prepared is prepared once, so a search over some thousand podcasts takes a few
 milliseconds. Case, accents, spaces and punctuation do not matter. An umlaut is found as "ö", "oe" and "o".
 */
@interface LWShelfSearch : NSObject

/**
 Prepares a search.

 @param podcasts The podcasts that can be found.
 @return The search. It does not notice later changes of the names.
 */
- (instancetype)initWithPodcasts:(NSArray<LWShelfPodcast *> *)podcasts NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 Finds podcasts.

 Every word of the text has to fit. Small typos are forgiven where nothing fits exactly.

 @param text What the listener typed.
 @return The best hits first: names before creators and beginnings of words before their middle. The number
         of followers decides between equal ones. Empty for a text without letters or digits.
 */
- (NSArray<LWShelfPodcast *> *)podcastsMatching:(NSString *)text;

@end

NS_ASSUME_NONNULL_END
