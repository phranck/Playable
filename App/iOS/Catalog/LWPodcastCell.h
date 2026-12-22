#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// One accessible navigation target for a grid tile or list row.
@interface LWPodcastCell : UICollectionViewCell

/**
 Measures the text area for all three columns so adjacent covers start on the same baseline.
 @param traits Current content size category and legibility settings.
 @returns Height below the square artwork in points.
 */
+ (CGFloat)captionHeightForTraits:(UITraitCollection *)traits;

/**
 Reserves enough space for all four fields beside the list cover.
 @param traits Current content size category and legibility settings.
 @returns The larger of the cover and the text block, in points.
 */
+ (CGFloat)listHeightForTraits:(UITraitCollection *)traits;

/**
 Updates an existing cell without invalidating unchanged artwork.
 @param channel Published podcast at the current index path.
 @param favorite Whether to show and announce the subscription mark.
 @param list Show the creator and status beside the cover when true, otherwise use grid captions.
 @param revision Catalog publication that permits previously failed artwork to retry.
 */
- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite list:(BOOL)list revision:(NSUInteger)revision;

@end
NS_ASSUME_NONNULL_END
