#import "LWLiveActivityDisplay.h"
#import "LWLivePlayer+NowPlaying.h"
#import "LWNowPlayingOutput.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Keeps the Live Activity in step with the player. Pass it as the output of an `LWNowPlaying`, which owns it and
 supplies the cover and the same command handler that headsets and the lock screen use. Main thread only.
 */
@interface LWLiveActivity : NSObject <LWNowPlayingOutput>
/**
 Observes the player without starting a card before something is selected.
 @param player The app's only session.
 @param display Destination of the card and source of its button taps.
 @param directory Folder shared with the extension, or `nil` without an App Group. The card then has no cover image.
 @returns An observer that removes its card on release.
 */
- (instancetype)initWithPlayer:(LWLivePlayer *)player display:(id<LWLiveActivityDisplay>)display
                coverDirectory:(nullable NSURL *)directory;
- (instancetype)init NS_UNAVAILABLE;
@end

NS_ASSUME_NONNULL_END
