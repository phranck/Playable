#import "LWLivePlayer+NowPlaying.h"
#import "LWChannel.h"

@implementation LWLivePlayer (NowPlaying)

/// Match the primary action in both players. For a live item iOS draws Stop in place of Pause as soon as
/// both are offered, so Stop is available only without a primary action, such as while connecting.
- (LWRemoteCommands)availableRemoteCommands {
    if (!self.currentChannel) return 0;
    switch (self.status) {
        case LWPlayerStatusPlaying:
            return LWRemotePause | LWRemoteToggle;
        case LWPlayerStatusPaused:
        case LWPlayerStatusEnded:
            if ([self canPlayIdentifier:self.currentChannel.channelId]) return LWRemotePlay | LWRemoteToggle;
            return LWRemoteStop;
        case LWPlayerStatusWaiting:
            return LWRemoteStop;
        case LWPlayerStatusUndefined:
            return 0;
    }
}

/// A queued Pause can arrive on either side of the recommendation. It can still cancel
/// automatic activation, even though the only advertised command while waiting is Stop.
/// Stop itself stays valid for every selection.
- (LWRemoteCommands)lateRemoteCommands {
    LWRemoteCommands pause = self.status == LWPlayerStatusPaused || self.isReactivatingAfterInterruption ? LWRemotePause : 0;
    return LWRemoteStop | pause;
}

@end
