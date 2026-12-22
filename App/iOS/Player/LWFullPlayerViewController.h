#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWPlayerPanel, LWPodcastFavorites;

/// Modal vertical player for the same live session as the bottom accessory.
@interface LWFullPlayerViewController : UIViewController
/**
 Builds a presentation without opening or closing a connection.
 @param compactPanel Source of the active session and ongoing artwork binding.
 @param favorites Selection shared with details, or `nil` for a transport-only fixture.
 @returns A controller whose collapse button keeps playback running. Stop dismisses it.
 */
- (instancetype)initWithCompactPanel:(LWPlayerPanel *)compactPanel favorites:(nullable LWPodcastFavorites *)favorites;
/// Call from the presentation completion. A canceled drag repeats it. A stop during expansion closes only an idle player.
- (void)presentationDidFinish;
@end
NS_ASSUME_NONNULL_END
