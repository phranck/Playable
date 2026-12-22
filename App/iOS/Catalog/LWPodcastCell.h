#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// One accessible navigation target. The title and count share a text size at every Dynamic Type setting.
@interface LWPodcastCell : UICollectionViewCell

/**
 Measures the text area for both columns so adjacent covers start on the same baseline.
 @param traits Current content size category and legibility settings.
 @returns Height below the square artwork in points.
 */
+ (CGFloat)captionHeightForTraits:(UITraitCollection *)traits;

/**
 Updates an existing cell without invalidating unchanged artwork.
 @param channel Published podcast at the current index path.
 @param favorite Whether to show and announce the subscription mark.
 */
- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite;

@end
NS_ASSUME_NONNULL_END
