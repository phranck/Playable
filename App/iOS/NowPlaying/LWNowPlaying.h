#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@class LWLivePlayer;

/// Retain one binding alongside the shared iPhone player. Create and release it on the main thread.
@interface LWNowPlaying : NSObject
/// An unbound instance cannot receive playback changes.
- (instancetype)init NS_UNAVAILABLE;
@end

/// The application supplies the system centers only when it owns playback.
@interface LWNowPlaying (System)
/**
 Observes the current session and publishes its live item for the lifetime of the binding.
 @param player The same session used by both player presentations.
 @returns A binding that registers remote controls only while a podcast is selected.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player;
@end
NS_ASSUME_NONNULL_END
