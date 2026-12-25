//
//  LWEpisodeWords.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisode.h"

NS_ASSUME_NONNULL_BEGIN

/// What is said about an episode in the language of the app.
@interface LWEpisodeWords : NSObject

/**
 A day as it stands beside an episode.

 @param date The day.
 @return For example "Dec 16", with the year where it is not the current one.
 */
+ (NSString *)textOfDate:(NSDate *)date;

/**
 A day with the full name of its month.

 @param date The day.
 @return For example "December 3".
 */
+ (NSString *)longTextOfDate:(NSDate *)date;

/**
 The small line below the title of an episode.

 @param episode The episode.
 @return What it is about and its date, or what is known of both.
 */
+ (NSString *)lineOfEpisode:(LWEpisode *)episode;

/**
 The time beside the title of an episode.

 @param episode The episode.
 @return What is left of a started one, else its length. Empty where nobody knows.
 */
+ (NSString *)timeOfEpisode:(LWEpisode *)episode;

/**
 Date and length for the head of its own sheet.

 @param episode The episode.
 @return For example "Dec 16, 1 h 28 min".
 */
+ (NSString *)factsOfEpisode:(LWEpisode *)episode;

/**
 What VoiceOver says for an episode.

 @param episode The episode.
 @return Its title, its date, its length and whether it was heard.
 */
+ (NSString *)labelOfEpisode:(LWEpisode *)episode;

@end

NS_ASSUME_NONNULL_END
