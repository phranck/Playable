#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN
/// Lends the covers of `LWImageCache` to the system, with the podcast's own feed cover first.
@interface LWNowPlayingCoverLoader : NSObject <LWNowPlayingCovers>
@end
NS_ASSUME_NONNULL_END
