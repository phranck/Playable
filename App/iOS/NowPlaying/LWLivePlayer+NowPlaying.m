#import "LWLivePlayer+NowPlaying.h"
#import "LWAppLanguage.h"
#import "LWChannelManager.h"
#import "LWPodcastPresentation.h"
#import "PFUser+Playable.h"

@implementation LWLivePlayer (NowPlaying)

- (LWRemoteCommands)availableRemoteCommands {
    LWRemoteCommands transport = self.transportCommands;
    /// Both directions reach the same podcasts, so one answer covers them.
    BOOL switches = transport && [self favoriteInDirection:LWRemoteNext];
    return transport | (switches ? LWRemoteNext | LWRemotePrevious : 0);
}

/// Match the primary action in both players. For a live item iOS draws Stop in place of Pause as soon as
/// both are offered, so Stop is available only without a primary action, such as while connecting.
- (LWRemoteCommands)transportCommands {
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

/// Name and creator belong to the podcast, the listeners to the connected registration.
- (NSString *)nowPlayingDetail {
    NSString *creator = self.currentPodcast.podcastCreator, *audience = self.currentChannel.audienceText;
    return creator && audience ? [NSString stringWithFormat:@"%@ · %@", creator, audience] : creator ?: audience;
}

/// The player itself already publishes catalog results and the listeners of its own broadcast.
- (NSArray<NSNotificationName> *)nowPlayingUpdates {
    return @[LWPodcastFavoritesDidChangeNotification, LWPushNotificationChannelStateUpdated, LWCatalogDidRegroupNotification,
             LWLivePlaybackAvailabilityDidChangeNotification, LWLivePlaybackSelectionDidChangeNotification,
             LWAppLanguageDidChangeNotification];
}

- (BOOL)switchPodcast:(LWRemoteCommands)direction {
    NSString *playable = [self playableIdentifierForPodcast:[self favoriteInDirection:direction]];
    return playable && [self requestIdentifier:playable];
}

/**
 Finds the neighbor among the favorites that can be played now, in the order of the catalog and around its ends.
 A requested podcast counts as the current one, so a second press moves on while the first still connects.
 @param direction `LWRemoteNext` or `LWRemotePrevious`.
 @returns A podcast other than the current one, or `nil`. From a podcast that is no favorite, Next leads to the
 first favorite and Previous to the last.
 */
- (LWChannel *)favoriteInDirection:(LWRemoteCommands)direction {
    NSString *current = self.requestedIdentifier ?: self.currentChannel.channelId;
    NSMutableArray<LWChannel *> *others = NSMutableArray.new;
    /// Number of favorites ahead of the current one.
    NSUInteger position = 0;
    for (LWChannel *podcast in self.catalog.liveChannels) {
        if (![self.favorites containsPodcast:podcast]) continue;
        if ([podcast memberWithId:current]) position = others.count;
        else if ([self playableIdentifierForPodcast:podcast]) [others addObject:podcast];
    }
    if (!others.count) return nil;
    NSUInteger step = direction == LWRemoteNext ? 0 : others.count - 1;
    return others[(position + step) % others.count];
}

@end
