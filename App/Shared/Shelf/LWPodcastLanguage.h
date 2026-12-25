//
//  LWPodcastLanguage.h
//  Whether a podcast is in English, which decides how its spine reads.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfPodcast.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Recognizes English podcasts on this device.

 The language the catalog names comes first. Without one the name and the description decide. A podcast that cannot be
 told for certain is not English, because an English name alone says little about a podcast.
 */
@interface LWPodcastLanguage : NSObject

/**
 Decides without keeping anything.

 @param podcast The podcast.
 @return Whether it is certainly English.
 */
+ (BOOL)isEnglish:(LWShelfPodcast *)podcast;

/**
 Decides once per podcast and keeps the answer until the app quits, so a spine never turns around on screen.

 Call it on the main thread. The text is examined on another one.

 @param podcast The podcast.
 @param done    Receives the answer on the main thread, at once where it is known.
 */
+ (void)examinePodcast:(LWShelfPodcast *)podcast completion:(void (^)(BOOL isEnglish))done;

@end

NS_ASSUME_NONNULL_END
