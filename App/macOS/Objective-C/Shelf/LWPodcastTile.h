//
//  LWPodcastTile.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"

NS_ASSUME_NONNULL_BEGIN

/// The width of a tile and the height of its cover, and the height of both cover and name with the gap below.
FOUNDATION_EXPORT const CGFloat LWPodcastTileWidth, LWPodcastTileHeight;

/// A cover with the name of the podcast below it and a red mark whilst it is on air.
@interface LWPodcastTile : LWPodcastCell

/**
 A tile without a podcast.

 @param source Delivers the cover.
 @return The tile in its size.
 */
- (instancetype)initWithSource:(id<LWShelfSource>)source;

/// Whether a filter hides it. It keeps its place, but nothing reaches it.
@property (nonatomic, getter=isFaded) BOOL faded;

@end

NS_ASSUME_NONNULL_END
