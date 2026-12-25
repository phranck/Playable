//
//  LWShelfSearch.h
//  Finds podcasts by a few typed letters.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/// How much of a text is searched for, in UTF-16 units. No name is that long, and whatever is pasted stays quick.
FOUNDATION_EXPORT const NSUInteger LWShelfSearchLimit;

/**
 Searches the names and the creators of podcasts.

 Everything that can be prepared is prepared once, so a search over some thousand podcasts takes a few
 milliseconds. Case, accents, spaces and punctuation do not matter. An umlaut is found as "ö", "oe" and "o", and
 "&", "und" and "and" find each other.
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
 Shortens a text to what is searched for.

 @param text What the listener typed or pasted.
 @return Its beginning, at most `LWShelfSearchLimit` long and never ending inside a character.
 */
+ (NSString *)searchableText:(NSString *)text;

/**
 Tells which letters of a name to mark for a search.

 @param text What the listener typed.
 @param name The name of a podcast or a person.
 @return The whole text where the name has it, otherwise its first word that occurs. An empty range where none does, as
         after a forgiven typo.
 */
+ (NSRange)rangeOfText:(NSString *)text inName:(NSString *)name;

/**
 Finds podcasts.

 Every word of the text has to fit. Small typos are forgiven where nothing fits exactly.

 @param text What the listener typed. Only `+searchableText:` of it counts.
 @return The best hits first: names before creators and beginnings of words before their middle. The number
         of followers decides between equal ones. Empty for a text without letters or digits.
 */
- (NSArray<LWShelfPodcast *> *)podcastsMatching:(NSString *)text;

@end

NS_ASSUME_NONNULL_END
