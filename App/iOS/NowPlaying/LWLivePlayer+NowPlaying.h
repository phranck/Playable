#import "LWLivePlayer.h"
#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN
/// Offers the primary action of both iPhone players and a change between live favorites to the lock screen,
/// headsets, cars and Control Center.
@interface LWLivePlayer (NowPlaying) <LWNowPlayingSession>
@end
NS_ASSUME_NONNULL_END
