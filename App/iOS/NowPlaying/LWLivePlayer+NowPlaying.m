#import "LWLivePlayer+NowPlaying.h"
#import "LWChannel.h"

@implementation LWLivePlayer (NowPlaying)

/// Match the primary action in both players. Only Stop is available while connecting.
- (LWRemoteCommands)availableRemoteCommands {
    if (!self.currentChannel) return 0;
    switch (self.status) {
        case LWPlayerStatusPlaying:
            return LWRemoteStop | LWRemotePause | LWRemoteToggle;
        case LWPlayerStatusPaused:
        case LWPlayerStatusEnded:
            if ([self canPlayIdentifier:self.currentChannel.channelId]) return LWRemoteStop | LWRemotePlay | LWRemoteToggle;
            return LWRemoteStop;
        case LWPlayerStatusWaiting:
            return LWRemoteStop;
        case LWPlayerStatusUndefined:
            return 0;
    }
}

/// A queued Pause can arrive on either side of the recommendation. It can still cancel
/// automatic activation, even though the only advertised command while waiting is Stop.
- (LWRemoteCommands)lateRemoteCommands {
    return self.status == LWPlayerStatusPaused || self.isReactivatingAfterInterruption ? LWRemotePause : 0;
}

@end
