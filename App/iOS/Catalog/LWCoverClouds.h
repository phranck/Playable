#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
/// Slowly drifting clouds in the colors of the cover, drawn behind the details and the full player.
@interface LWCoverClouds : UIView
/// Cover colors with the most common first. `nil` or an empty array fades the clouds out.
@property (nonatomic, copy, nullable) NSArray<UIColor *> *colors;
/// Secondary text above the clouds. The system's gray is too faint on colored ground.
@property (class, nonatomic, readonly) UIColor *secondaryTextColor;
/**
 Finds the main colors of a cover.
 @param image Accepted artwork, a placeholder symbol, or `nil` after clearing the binding.
 @returns Up to four clearly different colors with the most common first, or `nil` for a placeholder or empty image.
 */
+ (nullable NSArray<UIColor *> *)colorsForCover:(nullable UIImage *)image;
@end
NS_ASSUME_NONNULL_END
