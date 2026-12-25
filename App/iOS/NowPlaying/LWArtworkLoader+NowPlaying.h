#import "LWArtworkLoader.h"
#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN
/// A catalog subscription already offers everything the binding needs from a pending cover.
@interface LWArtworkRequest (NowPlaying) <LWNowPlayingCoverRequest>
@end

/// Shares transfers and decoded images with the catalog and both player views.
@interface LWArtworkLoader (NowPlaying) <LWNowPlayingCovers>
@end
NS_ASSUME_NONNULL_END
