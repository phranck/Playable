#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
/// Slowly drifting clouds in the colors of the cover, drawn behind the full player.
@interface LWPlayerClouds : UIView
/// Cover colors with the most common first. `nil` or an empty array fades the clouds out.
@property (nonatomic, copy, nullable) NSArray<UIColor *> *colors;
@end
NS_ASSUME_NONNULL_END
