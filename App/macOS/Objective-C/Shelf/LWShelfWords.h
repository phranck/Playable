//
//  LWShelfWords.h
//  What the shelf says about a podcast, in print and to VoiceOver.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/// The texts of the shelf in the language of the app.
@interface LWShelfWords : NSObject

/**
 The small addition behind the name on a spine.

 @param podcast The podcast.
 @param now     The time the length of a broadcast is counted to.
 @return For example "Live for 34 min", or `nil` where nothing is on or nobody knows since when.
 */
+ (nullable NSString *)noteOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now;

/**
 The broadcast of a podcast, or when the last one was.

 @param podcast The podcast.
 @param now     The time everything is counted to.
 @return For example "Live for 34 min" or "Last active 3 days ago", or `nil` where nothing is known.
 */
+ (nullable NSString *)stateOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now;

/**
 What the button that subscribes does next.

 @param podcast The podcast.
 @return Subscribing or unsubscribing, for its tooltip.
 */
+ (NSString *)actionOfSubscriptionTo:(LWShelfPodcast *)podcast;

/**
 The broadcast of a podcast and how many hear it.

 @param podcast The podcast.
 @param now     The time the length of a broadcast is counted to.
 @return For example "Live for 34 min, 12 Listeners", or `nil` where nothing is on.
 */
+ (nullable NSString *)broadcastOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now;

/**
 How many people follow a podcast.

 @param podcast The podcast.
 @return For example "1,234 subscribers", or `nil` where nobody does or nothing is known.
 */
+ (nullable NSString *)followersOfPodcast:(LWShelfPodcast *)podcast;

/**
 What is known about a podcast besides its name and its text.

 @param podcast The podcast.
 @param now     The time everything is counted to.
 @return Its broadcast with its listeners or its last one, and how many follow it. Empty where nothing is known.
 */
+ (NSString *)factsOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now;

/**
 What VoiceOver says for a book.

 @param podcast The podcast.
 @param now     The time the length of a broadcast is counted to.
 @return Its name, its broadcast, its listeners and whether it is pinned, separated by commas.
 */
+ (NSString *)labelOfPodcast:(LWShelfPodcast *)podcast now:(NSDate *)now;

/**
 A length in hours and minutes.

 @param seconds The length.
 @return For example "1 h 35 min" or "34 min".
 */
+ (NSString *)textOfLength:(NSTimeInterval)seconds;

/**
 What is left of an episode. A minute that has begun counts.

 @param seconds The time until its end.
 @return For example "54 min left".
 */
+ (NSString *)restOfLength:(NSTimeInterval)seconds;

/**
 The name of a fixed spine.

 @param page `LWShelfPageToday` to `LWShelfPageSearch`, as a number.
 @return The name, which is also the heading of its sheet.
 */
+ (NSString *)nameOfPage:(NSInteger)page;

/**
 What stands in place of a missing cover.

 @param name The name of the podcast.
 @return Its first letter as a capital, or an empty text for an empty name.
 */
+ (NSString *)initialOfPodcast:(NSString *)name;

@end

NS_ASSUME_NONNULL_END
