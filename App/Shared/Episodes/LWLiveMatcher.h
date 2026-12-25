//
//  LWLiveMatcher.h
//  Finds the live registration of a podcast that is followed by its feed.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

@class LWChannel, LWLibraryPodcast;

NS_ASSUME_NONNULL_BEGIN

/// Finds podcasts that are known by their feed and by a live registration. What was compared once is kept for the next time.
@interface LWLiveMatcher : NSObject

/**
 Two are the same podcast when their feeds or their websites agree, in this order. A website that several of the podcasts
 share says nothing without the name. A name alone counts only for a live podcast with neither a feed nor a website,
 because different podcasts have the same name.

 @param podcasts Podcasts with a feed.
 @param channels The live podcasts as the catalog shows them. Each of their registrations counts.
 @return The `channelId` of the live podcast by the ID of the other one, for all that have one.
 */
- (NSDictionary<NSString *, NSString *> *)matchesOf:(NSArray<LWLibraryPodcast *> *)podcasts among:(NSArray<LWChannel *> *)channels;

@end

NS_ASSUME_NONNULL_END
