#import "LWPlayer.h"
#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN
/// Offers what the play and stop buttons do to Control Center, media keys and headphones.
@interface LWPlayer (NowPlaying) <LWNowPlayingSession>
@end
NS_ASSUME_NONNULL_END
