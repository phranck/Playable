//
//  LWBookEpisodes.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeSheet.h"
#import "LWEpisodesPage.h"
#import "LWShelfSource.h"

NS_ASSUME_NONNULL_BEGIN

/**
 The episodes of the podcast that is pulled out: the list on its front and the second sheet.

 It loads both from the source and keeps them up to date. Where they lie is the business of the shelf.
 */
@interface LWBookEpisodes : NSObject

/**
 Begins to load the episodes.

 @param podcast The podcast.
 @param source  Where the episodes come from and who plays them.
 @return The episodes, still with an empty list.
 */
- (instancetype)initWithPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// The podcast as it is known now.
@property (nonatomic, strong) LWShelfPodcast *podcast;

/// The list.
@property (nonatomic, readonly) LWEpisodesPage *page;

/// The second sheet as soon as it has something to show, or `nil`.
@property (nonatomic, readonly, nullable) LWEpisodeSheet *sheet;

/// What the second sheet shows: the number of an episode, `LWShelfWholeText`, or 0 for nothing.
@property (nonatomic) int64_t open;

/// Called for an episode in the list. `isStep` tells the arrows, which only ever open.
@property (nonatomic, copy, nullable) void (^choose)(int64_t number, BOOL isStep);

/// Called when `sheet` appeared.
@property (nonatomic, copy, nullable) dispatch_block_t didFillSheet;

/// Called when the episode to show is gone.
@property (nonatomic, copy, nullable) dispatch_block_t didLoseEpisode;

/// Colors list and sheet for the podcast.
- (void)setGround:(NSColor *)ground ink:(NSColor *)ink;

/**
 Does what an arrow or the return key does in a podcast, wherever the focus is.

 @param event The key press.
 @return `NO` for every other key.
 */
- (BOOL)useKey:(NSEvent *)event;

@end

NS_ASSUME_NONNULL_END
