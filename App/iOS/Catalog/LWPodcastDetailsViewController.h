#import "LWCatalogViewController.h"

NS_ASSUME_NONNULL_BEGIN
@class LWPlayerPanel;

/// Scrollable podcast metadata and available actions for one persistent catalog identity.
@interface LWPodcastDetailsViewController : UIViewController

/// Use the presenting viewport's scale before navigation attaches this view. Zero uses the local traits.
@property (nonatomic) CGFloat artworkScale;

/// The presenting catalog advances this value when fresh artwork can be retried.
@property (nonatomic) NSUInteger artworkRevision;

/// Its colors also apply to the buttons while something plays. Absent without a player.
@property (nonatomic, weak, nullable) LWPlayerPanel *miniPlayer;

/// The selected identifier survives filtering and reordering in the presenting grid.
@property (nonatomic, readonly) NSString *channelID;

/**
 Updates visible fields without losing an active selection in unchanged text.
 @param channel Current published object for this identity.
 @param favorite Whether this listener follows the podcast.
 @param listen Optional action provider, queried only for a playable podcast.
 @param favorites Shared selection and retry status. A standalone read-only preview passes `nil`.
 */
- (void)showChannel:(LWChannel *)channel favorite:(BOOL)favorite listen:(nullable LWPodcastActionProvider)listen favorites:(nullable LWPodcastFavorites *)favorites;

@end
NS_ASSUME_NONNULL_END
