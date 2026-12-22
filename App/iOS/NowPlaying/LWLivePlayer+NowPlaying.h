#import "LWLivePlayer.h"
#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN
/// Offers the primary action of both iPhone players to the lock screen, headsets and Control Center.
@interface LWLivePlayer (NowPlaying) <LWNowPlayingSession>
@end
NS_ASSUME_NONNULL_END
