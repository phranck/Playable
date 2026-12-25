#import "LWPlayer+NowPlaying.h"
#import "LWChannel+PodcastText.h"
#import "LWLibraryPodcast.h"

@implementation LWPlayer (NowPlaying)

/// The same choice `-togglePlayback` makes, so a media key never disagrees with the visible button.
- (LWRemoteCommands)availableRemoteCommands {
    if ((!self.currentChannel && !self.currentEpisode) || self.status == LWPlayerStatusUndefined) return 0;
    LWRemoteCommands timeline = self.currentEpisode ? LWRemoteSkipBack | LWRemoteSkipAhead | LWRemoteSeek : 0;
    return timeline | LWRemoteStop | LWRemoteToggle | (self.offersPause ? LWRemotePause : LWRemotePlay);
}

/// Pause is already offered while connecting, so no late event needs an exception.
- (LWRemoteCommands)lateRemoteCommands { return 0; }

- (NSString *)nowPlayingDetail { return self.currentEpisode ? self.currentEpisodePodcast.name : self.currentPodcast.podcastCreator; }

- (NSArray<NSNotificationName> *)nowPlayingUpdates { return @[]; }

- (void)resumeLive { [self resume]; }

/// The Mac offers no change of podcast to the system.
- (BOOL)switchPodcast:(LWRemoteCommands)direction { return NO; }

@end
