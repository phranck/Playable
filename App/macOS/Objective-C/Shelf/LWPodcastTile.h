//
//  LWPodcastTile.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"

NS_ASSUME_NONNULL_BEGIN

/// The smallest width of a tile and height of its cover, and the height of both cover and name with the gap below. A wider one is as much higher.
FOUNDATION_EXPORT const CGFloat LWPodcastTileWidth, LWPodcastTileHeight;

/// The smallest size of a tile with a button. A wider one is as much higher, because its cover is square.
FOUNDATION_EXPORT const NSSize LWPodcastTileLeastSize;

/// How far a tile with a button reaches beyond its cover on the left and on the right.
FOUNDATION_EXPORT const CGFloat LWPodcastTileReach;

/// A cover with the name of the podcast and the number of its followers below it, and a red mark whilst it is on air.
@interface LWPodcastTile : LWPodcastCell

/**
 A tile without a podcast.

 @param source Delivers the cover.
 @return The tile in its size.
 */
- (instancetype)initWithSource:(id<LWShelfSource>)source;

/**
 A larger tile without a podcast. Below the name it tells the state of the podcast and how many follow it, and it has a button to subscribe.

 @param source Delivers the cover and carries out the subscription.
 @return The tile in its smallest size.
 */
- (instancetype)initWithButtonAndSource:(id<LWShelfSource>)source;

/// Whether a filter hides it. It keeps its place, but nothing reaches it.
@property (nonatomic, getter=isFaded) BOOL faded;

@end

NS_ASSUME_NONNULL_END
