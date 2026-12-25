//
//  LWShelfPlayerWords.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPlayer.h"

NS_ASSUME_NONNULL_BEGIN

/// The texts of the player in the language of the app.
@interface LWShelfPlayerWords : NSObject

/**
 A length of time as on a clock.

 @param seconds The time. Parts of a second are left out.
 @return For example "41:30" or "1:02:05".
 */
+ (NSString *)textOfTime:(NSTimeInterval)seconds;

/**
 Says why nothing is heard, without any request for it.

 @param player The player.
 @return A short sentence, or `nil` where the time stands instead.
 */
+ (nullable NSString *)messageOfPlayer:(LWShelfPlayer *)player;

/**
 What VoiceOver says for the round button.

 @param player The player.
 @return What pressing it does.
 */
+ (NSString *)labelOfButton:(LWShelfPlayer *)player;

/**
 The line below the name of what is played.

 @param player The player.
 @return Why nothing is heard, or else the time for a broadcast and the name of the podcast for an episode.
 */
+ (NSString *)lineOfPlayer:(LWShelfPlayer *)player;

/**
 How much of the episode is left.

 @param player The player.
 @return For example "54 min left", or an empty text for a broadcast and where nobody knows.
 */
+ (NSString *)restOfPlayer:(LWShelfPlayer *)player;

/**
 What VoiceOver says for the band.

 @param player The player with an episode.
 @return For example "41 minutes of 1 hour 35 minutes, chapter Charging at home".
 */
+ (NSString *)progressOfPlayer:(LWShelfPlayer *)player;

/**
 How many people listen.

 @param count The number.
 @return For example "214 listeners", or an empty text for `0`.
 */
+ (NSString *)textOfListeners:(NSInteger)count;

/// The name of the page for speakers and volume.
@property (class, nonatomic, readonly) NSString *soundPage;

/// The name of the page for the chapters.
@property (class, nonatomic, readonly) NSString *chaptersPage;

/// What the two buttons do that go one step back or ahead.
@property (class, nonatomic, readonly) NSString *skipBack, *skipAhead;

/// The button that tries again.
@property (class, nonatomic, readonly) NSString *tryAgain;

@end

NS_ASSUME_NONNULL_END
