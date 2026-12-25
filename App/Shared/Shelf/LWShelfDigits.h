//
//  LWShelfDigits.h
//  The digits that open pinned podcasts.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The digits for podcasts. Those before belong to the pages.
FOUNDATION_EXPORT const NSUInteger LWShelfFirstDigit, LWShelfLastDigit;

/**
 Remembers which pinned podcast each digit opens.

 A digit stays with its podcast until the podcast leaves the shelf or the listener changes it. Nothing else moves it.
 Main thread only.
 */
@interface LWShelfDigits : NSObject

/**
 The digits as they were kept last.

 @param defaults Keeps them on this Mac.
 @return The digits.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 Frees the digits of podcasts that left, and gives every free digit to the first podcast without one.

 @param identifiers Every pinned podcast, the one pinned first in front.
 */
- (void)keepPodcasts:(NSArray<NSString *> *)identifiers;

/**
 The podcast a digit opens.

 @param digit Any number.
 @return Its identifier as it was pinned, or `nil` for a free digit.
 */
- (nullable NSString *)podcastAtDigit:(NSUInteger)digit;

/**
 The digit of a podcast.

 @param identifier The identifier as it was pinned.
 @return The digit, or 0 where it has none.
 */
- (NSUInteger)digitOfPodcast:(NSString *)identifier;

/**
 Gives a digit to a pinned podcast. Whoever had it gets the one that becomes free.

 @param digit      From `LWShelfFirstDigit` to `LWShelfLastDigit`. Others change nothing.
 @param identifier The identifier as it was pinned. One that is not pinned changes nothing.
 */
- (void)giveDigit:(NSUInteger)digit toPodcast:(NSString *)identifier;

@end

NS_ASSUME_NONNULL_END
