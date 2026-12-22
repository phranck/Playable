#import <UIKit/UIKit.h>
#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN

/// Text and link rules common to grid cells and details. Values always reflect the latest adopted object.
@interface LWChannel (PodcastPresentation)
/// A nonempty display name, falling back to the catalog identifier if necessary.
@property (nonatomic, readonly) NSString *podcastTitle;
/// The speaker or publisher. Empty and null fields yield `nil`.
@property (nonatomic, readonly, nullable) NSString *podcastCreator;
/// The full selectable description or `nil` if absent.
@property (nonatomic, readonly, nullable) NSString *podcastSummary;
/// A localized audience or follower count, depending on `isLive`.
@property (nonatomic, readonly) NSString *audienceText;
/// Localized broadcast state, absent for offline and undefined channels.
@property (nonatomic, readonly, nullable) NSString *badgeText;
/// Validated public links in website, social and chat order, empty when none are available.
@property (nonatomic, readonly) NSArray<UIAction *> *podcastLinks;
@end

NS_ASSUME_NONNULL_END
