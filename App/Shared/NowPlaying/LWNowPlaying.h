#import "LWNowPlayingSession.h"

NS_ASSUME_NONNULL_BEGIN

/// Retain one binding alongside the app's shared player. Create and release it on the main thread.
@interface LWNowPlaying : NSObject
/// An unbound instance cannot receive playback changes.
- (instancetype)init NS_UNAVAILABLE;
@end

/// The application supplies the system centers only when it owns playback.
@interface LWNowPlaying (System)
/**
 Observes the current session and publishes its live item for the lifetime of the binding.
 @param player The same session used by the app's own player controls.
 @param loader The covers the app already keeps for its views.
 @returns A binding that registers remote controls only while a podcast is selected.
 */
- (instancetype)initWithPlayer:(LWPlaybackSession<LWNowPlayingSession> *)player loader:(id<LWNowPlayingCovers>)loader;
@end
NS_ASSUME_NONNULL_END
