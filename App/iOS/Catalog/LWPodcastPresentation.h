#import <UIKit/UIKit.h>
#import "LWChannel+PodcastText.h"

NS_ASSUME_NONNULL_BEGIN

/// Counts, badges and link rules common to grid cells and details. Values always reflect the latest adopted object.
@interface LWChannel (PodcastPresentation)
/// A localized audience or follower count, depending on `isLive`.
@property (nonatomic, readonly) NSString *audienceText;
/// Localized broadcast state, absent for offline and undefined channels.
@property (nonatomic, readonly, nullable) NSString *badgeText;
/// Validated public links in website, social and chat order, empty when none are available.
@property (nonatomic, readonly) NSArray<UIAction *> *podcastLinks;
@end

NS_ASSUME_NONNULL_END
