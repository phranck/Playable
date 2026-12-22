#import "LWLinkRouter.h"
#import "LWShareLink.h"
#import "LWLivePlayer.h"
#import "LWChannelManager.h"
#import "LWChannel.h"
#import "LWPodcastPresentation.h"

@interface LWLinkRouter ()
@property (nonatomic, strong) LWChannelManager *catalog;
@property (nonatomic, strong, nullable) LWLivePlayer *player;
@property (nonatomic, weak) id<LWLinkPresenting> presenter;
@property (nonatomic, copy) dispatch_block_t refresh;
/// Latest identifier still waiting for an answer from the catalog.
@property (nonatomic, copy, nullable) NSString *target;
/// Details open once per request. The listener may already have gone back while a refresh runs.
@property (nonatomic) BOOL shown;
/// Podcast whose switch has not finished, observed only to report a failure.
@property (nonatomic, copy, nullable) NSString *switching;
/// The attempt for `switching`. Absent while the player is still creating it.
@property (nonatomic, strong, nullable) LWPlaybackSelection *selection;
@end

@implementation LWLinkRouter

- (instancetype)initWithCatalog:(LWChannelManager *)catalog player:(LWLivePlayer *)player
                      presenter:(id<LWLinkPresenting>)presenter refresh:(dispatch_block_t)refresh {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _player = player;
    _presenter = presenter;
    _refresh = [refresh copy];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(catalogAnswered:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(catalogAnswered:) name:LWUserSessionRecoveryFailedNotification object:nil];
    if (player) {
        for (NSNotificationName name in @[LWLivePlaybackSelectionDidChangeNotification, LWPlaybackDidChangeNotification]) {
            [center addObserver:self selector:@selector(playbackChanged:) name:name object:player];
        }
    }
    return self;
}

- (BOOL)openURL:(NSURL *)url { return [self openIdentifier:[LWShareLink channelIdFromURL:url]]; }

- (BOOL)openNotificationUserInfo:(NSDictionary *)userInfo {
    return [self openIdentifier:[LWShareLink channelIdFromNotificationUserInfo:userInfo]];
}

/**
 Replaces any earlier target that is still waiting.
 @param identifier Validated identifier, or `nil` for a request that failed validation.
 @returns Whether there was anything to open.
 */
- (BOOL)openIdentifier:(NSString *)identifier {
    if (!identifier) {
        [self.presenter showNotice:self.unavailable];
        return NO;
    }
    self.target = identifier;
    self.shown = NO;
    if (self.catalog.liveChannels) [self resolveWithFreshCatalog:NO];
    /// A first load that already failed has no result on its way.
    else if (self.catalog.lastError) self.refresh();
    return YES;
}

/**
 A failed refresh also ends the wait, because the loaded catalog is then the best answer there is.
 @param note Published result, or a session failure that prevents one.
 */
- (void)catalogAnswered:(NSNotification *)note {
    [self resolveWithFreshCatalog:YES];
    [self playbackChanged:note];
}

/**
 Opens details and settles playback for the waiting target.
 @param fresh `NO` for a catalog loaded earlier. Coming from the background it can miss the very
 broadcast a notification announces, so only a new result may turn a target down.
 */
- (void)resolveWithFreshCatalog:(BOOL)fresh {
    NSString *identifier = self.target;
    if (!identifier || !self.catalog.liveChannels) return;
    /// The identifier can name any registration of the podcast.
    LWChannel *channel = [self.catalog podcastWithId:identifier];
    if (channel && !self.shown) {
        self.shown = YES;
        [self.presenter showPodcast:channel];
    }
    /// The player keeps a running or pending connection to this podcast and resumes a paused one live.
    NSString *connected = self.player.currentChannel.channelId;
    if (([connected isEqual:identifier] || [channel memberWithId:connected]) && [self.player requestIdentifier:connected]) {
        self.target = nil;
        return;
    }
    NSString *playable = [self.player playableIdentifierForPodcast:channel];
    if (playable) {
        self.target = nil;
        [self switchToIdentifier:playable];
        return;
    }
    if (!fresh) {
        self.refresh();
        return;
    }
    self.target = nil;
    [self.presenter showNotice:channel ? [self offline:channel] : self.unavailable];
}

/**
 Leaves the current stream in charge until the player has validated the new address.
 @param identifier Playable registration other than the current one.
 */
- (void)switchToIdentifier:(NSString *)identifier {
    self.selection = nil;
    self.switching = identifier;
    /// A failure can be published before the attempt is returned.
    LWPlaybackSelection *selection = [self.player selectIdentifier:identifier];
    if (![self.switching isEqual:identifier]) return;
    self.selection = selection;
    [self playbackChanged:nil];
}

/**
 Reports a failed switch once. A switch the listener canceled or replaced ends silently, and a first
 start that fails is already explained by the player itself.
 @param note Change of playback or catalog, or `nil` right after the attempt was made.
 */
- (void)playbackChanged:(NSNotification *)note {
    NSString *identifier = self.switching;
    if (!identifier) return;
    BOOL failed = [note.userInfo[LWLivePlaybackFailedIdentifierKey] isEqual:identifier];
    if (!failed && (!self.selection || [self.player statusForSelection:self.selection] == LWPlayerStatusWaiting)) return;
    BOOL playable = [self.player canPlayIdentifier:identifier];
    self.switching = nil;
    self.selection = nil;
    if (!failed && playable) return;
    LWChannel *channel = [self.catalog podcastWithId:identifier];
    if (!channel) [self.presenter showNotice:self.unavailable];
    else if (!playable) [self.presenter showNotice:[self offline:channel]];
    else [self.presenter showNotice:[NSString stringWithFormat:NSLocalizedStringFromTable(@"“%@” couldn’t be started.", @"Links",
        @"The current podcast keeps playing because the requested one failed"), channel.podcastTitle]];
}

/// Malformed and unknown targets read the same, because the listener can do nothing different about either.
- (NSString *)unavailable {
    return NSLocalizedStringFromTable(@"This podcast isn’t available.", @"Links", @"A link or notification names no podcast in the catalog");
}

/**
 Names a known podcast that cannot be heard at the moment.
 @param channel Podcast whose details are open.
 */
- (NSString *)offline:(LWChannel *)channel {
    return [NSString stringWithFormat:NSLocalizedStringFromTable(@"“%@” isn’t live right now.", @"Links",
        @"A link or notification names a podcast that is not broadcasting"), channel.podcastTitle];
}
@end
