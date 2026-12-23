#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel, LWPodcastCover;

/// One accessible navigation target for a grid tile.
@interface LWPodcastCell : UICollectionViewCell

/// The controller sets the thumbnail size of its artwork before each binding.
@property (nonatomic, readonly) LWPodcastCover *cover;

/**
 Measures the text area for all three columns so adjacent covers start on the same baseline.
 @param traits Current content size category and legibility settings.
 @returns Height below the square artwork in points.
 */
+ (CGFloat)captionHeightForTraits:(UITraitCollection *)traits;

/**
 Updates an existing cell without invalidating unchanged artwork.
 @param channel Published podcast at the current index path.
 @param favorite Whether to show and announce the subscription mark.
 @param revision Catalog publication that permits previously failed artwork to retry.
 */
- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite revision:(NSUInteger)revision;

@end
NS_ASSUME_NONNULL_END
