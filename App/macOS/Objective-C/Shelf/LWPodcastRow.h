//
//  LWPodcastRow.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPillButton.h"
#import "LWPodcastCell.h"

NS_ASSUME_NONNULL_BEGIN

/// The height of a row with everything, and of one with only a name.
FOUNDATION_EXPORT const CGFloat LWPodcastRowHeight, LWPodcastRowHeightCompact;

/// The cover of a podcast, its name, what it says about itself and a button to subscribe.
@interface LWPodcastRow : LWPodcastCell

/**
 A row without a podcast. It reaches a little beyond its letters and its cover on both sides, see `LWPodcastRowReach`.

 @param width     Its width in points.
 @param source    Delivers the cover and carries out the subscription.
 @param isCompact Whether it shows only cover, name and creator.
 @return The row in its size.
 */
- (instancetype)initWithWidth:(CGFloat)width source:(id<LWShelfSource>)source compact:(BOOL)isCompact;

/// Filled whilst nobody follows the podcast, and chosen afterwards.
@property (nonatomic, readonly) LWPillButton *subscribe;

@end

/// How far the ground of a row reaches beyond its cover and its button.
FOUNDATION_EXPORT const CGFloat LWPodcastRowReach;

NS_ASSUME_NONNULL_END
