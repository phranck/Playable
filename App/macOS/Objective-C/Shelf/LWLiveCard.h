//
//  LWLiveCard.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPodcastCell.h"

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT const CGFloat LWLiveCardWidth, LWLiveCardHeight;

/// A broadcast in the colors of its podcast. A click plays it at once and pauses it whilst it plays.
@interface LWLiveCard : LWPodcastCell

/**
 A card without a podcast.

 @param source Delivers the cover and plays.
 @return The card in its size.
 */
- (instancetype)initWithSource:(id<LWShelfSource>)source;

/// Whether this broadcast plays. Then the bars follow its sound.
@property (nonatomic, getter=isListening) BOOL listening;

/// Whether the bars may move by themselves.
@property (nonatomic, getter=isAwake) BOOL awake;

/**
 Shows the loudness whilst this broadcast plays.

 @param bands From low to high, each from 0 to 1.
 */
- (void)showLevels:(NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
