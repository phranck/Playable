#import "LWPlayer+NowPlaying.h"
#import "LWChannel+PodcastText.h"

@implementation LWPlayer (NowPlaying)

/// The same choice `-togglePlayback` makes, so a media key never disagrees with the visible button.
- (LWRemoteCommands)availableRemoteCommands {
    if (!self.currentChannel) return 0;
    switch (self.status) {
        case LWPlayerStatusPlaying:
        case LWPlayerStatusWaiting:
            return LWRemoteStop | LWRemotePause | LWRemoteToggle;
        case LWPlayerStatusPaused:
        case LWPlayerStatusEnded:
            return LWRemoteStop | LWRemotePlay | LWRemoteToggle;
        case LWPlayerStatusUndefined:
            return 0;
    }
}

/// Pause is already offered while connecting, so no late event needs an exception.
- (LWRemoteCommands)lateRemoteCommands { return 0; }

- (NSString *)nowPlayingDetail { return self.currentPodcast.podcastCreator; }

- (NSArray<NSNotificationName> *)nowPlayingUpdates { return @[]; }

- (void)resumeLive { [self resume]; }

/// The Mac offers no change of podcast to the system.
- (BOOL)switchPodcast:(LWRemoteCommands)direction { return NO; }

@end
