#import "LWLivePlayer.h"
#import "LWPlaybackSession_Private.h"
#import "LWChannelManager.h"
#import "LWBackendSwitch.h"
#import "LWChannel+Convenience.h"

NSNotificationName const LWLivePlaybackAvailabilityDidChangeNotification = @"LWLivePlaybackAvailabilityDidChangeNotification";

/// One selection stays distinct even if a later request names the same playlist and channel.
@interface LWPlaylistSelection : NSObject
/// Catalog objects can change in place. Keep the requested identity and address by value.
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSURL *url;
/// Only the playlist request runs while the previous channel is playing.
@property (nonatomic, strong) NSURLSessionDataTask *task;
@end

@implementation LWPlaylistSelection
@end

/// Pending state events can precede publication of the new channel objects.
@interface LWLivePlayer ()
/// The manager keeps channel identity stable across successful refreshes.
@property (nonatomic, strong) LWChannelManager *catalog;
/// Tests use a private defaults domain.
@property (nonatomic, strong) NSUserDefaults *defaults;
/// A push without a sending catalog can revoke playback before the manager knows the new state.
@property (nonatomic, strong) NSMutableSet<NSString *> *offline;
/// A failed publication keeps the same image retry generation.
@property (nonatomic) NSUInteger artworkRevision;
/// Only this selection can commit a replacement on the main queue. Initially `nil`.
@property (nonatomic, strong, nullable) LWPlaylistSelection *pending;
@end

@implementation LWLivePlayer

+ (instancetype)scenePlayerWithCatalog:(LWChannelManager *)catalog {
    if (!LWBackendSwitch.applicationId) return nil;
    return [[self alloc] initWithCatalog:catalog defaults:NSUserDefaults.standardUserDefaults];
}

- (instancetype)initWithCatalog:(LWChannelManager *)catalog defaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _defaults = defaults;
    _offline = NSMutableSet.new;
    /// A failed catalog refresh has no authority to dismiss the player.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(loaded:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(stateChanged:) name:LWPushNotificationChannelStateUpdated object:nil];
    [center addObserver:self selector:@selector(listenersChanged:) name:LWPushNotificationChannelListenerCountUpdated object:nil];
    for (NSNotificationName name in @[LWDidChangeSpectrumSettingNotification, LWDidChangeSpectrumStyleNotification]) {
        [center addObserver:self selector:@selector(preferenceChanged:) name:name object:nil];
    }
    return self;
}

- (void)dealloc {
    [_pending.task cancel];
}

/// Resolve again at activation because an action can outlive its original catalog row.
- (LWChannel *)liveChannel:(NSString *)identifier {
    if (!identifier.length || [self.offline containsObject:identifier]) return nil;
    /// Only the manager's unfiltered result can decide whether a show still exists.
    LWChannel *channel = [self.catalog loadedChannelWithId:identifier];
    return channel.isLive && channel.isEnabled ? channel : nil;
}

- (BOOL)canPlayIdentifier:(NSString *)identifier {
    return [LWAudioStream acceptsURL:[self liveChannel:identifier].streamURL];
}

- (BOOL)requestIdentifier:(NSString *)identifier {
    /// Neither a second tap nor an external request can duplicate a live connection.
    BOOL same = [self.currentChannel.channelId isEqualToString:identifier];
    if (same && self.status != LWPlayerStatusPaused) {
        [self cancelSelection];
        return YES;
    }
    return [self connectIdentifier:identifier];
}

/**
 Validates the catalog before closing a stream. Initial starts and retries show progress immediately.
 @param identifier Requested podcast, independent of filters.
 @returns Whether the request is valid, including a pending playlist check.
 */
- (BOOL)connectIdentifier:(NSString *)identifier {
    /// A repeated request joins the same lookup only while its catalog address still matches.
    LWChannel *channel = [self liveChannel:identifier];
    NSURL *url = channel.streamURL;
    if ([self.pending.identifier isEqualToString:identifier] && [self.pending.url isEqual:url]) return YES;
    [self cancelSelection];
    if (![LWAudioStream acceptsURL:url]) return NO;
    if (!self.currentChannel || [self.currentChannel.channelId isEqualToString:identifier] || ![LWAudioStream namesPlaylist:url]) {
        [self startChannel:channel atURL:url];
        return YES;
    }

    /// A canceled selection must never regain authority when the same podcast goes live again.
    LWPlaylistSelection *selection = LWPlaylistSelection.new;
    selection.identifier = identifier;
    selection.url = url;
    self.pending = selection;
    __weak LWLivePlayer *weakPlayer = self;
    __weak LWPlaylistSelection *weakSelection = selection;
    selection.task = [self resolvePlaylist:url completion:^(NSURL *address) {
        /// Recheck both identities after any events queued ahead of the response.
        LWLivePlayer *player = weakPlayer;
        LWPlaylistSelection *request = weakSelection;
        if (!request || player.pending != request) return;
        LWChannel *target = [player currentTarget];
        player.pending = nil;
        if (!target || ![LWAudioStream acceptsURL:address] || [LWAudioStream namesPlaylist:address]) return;
        [player startChannel:target atURL:address];
    }];
    return YES;
}

/**
 Serializes the result with playback actions and catalog events.
 @param url Validated playlist URL.
 @param completion Receives the parsed stream address or `nil` on failure on the main queue.
 @returns The request that a later selection can cancel.
 */
- (NSURLSessionDataTask *)resolvePlaylist:(NSURL *)url completion:(void (^)(NSURL *))completion {
    return [LWAudioStream resolvePlaylist:url completion:^(NSURL *address, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error ? nil : address); });
    }];
}

/// Returns the latest live record only if the requested identity and playlist still match.
- (LWChannel *)currentTarget {
    LWChannel *target = [self liveChannel:self.pending.identifier];
    return [target.streamURL isEqual:self.pending.url] ? target : nil;
}

/// Revoke the selection before cancellation can report a result.
- (void)cancelSelection {
    NSURLSessionDataTask *task = self.pending.task;
    self.pending = nil;
    [task cancel];
}

- (void)stop {
    [self cancelSelection];
    [super stop];
}

- (void)resumeLive {
    if (self.status == LWPlayerStatusPaused || self.status == LWPlayerStatusEnded) {
        [self connectIdentifier:self.currentChannel.channelId];
    }
}

/// A pending connection offers Stop alone. Pause becomes available with the first audio.
- (void)pause {
    [self cancelSelection];
    if (self.status == LWPlayerStatusPlaying) [super pause];
}

/// An interrupted broadcast stays visible while live, including an initial connection failure.
- (void)playbackFailed:(NSError *)error {
    if ([self liveChannel:self.currentChannel.channelId]) [super playbackFailed:error];
    else [self stop];
}

/// The channel already contains the new count. Never apply a delayed number to a different show.
- (void)listenersChanged:(NSNotification *)note {
    if ([self.currentChannel.channelId isEqual:note.userInfo[kUserInfoChannelIdKey]]) [self publishPlayback];
}

/// Explicit state precedes the replacement Parse object. Missing state waits for the full publication.
- (void)stateChanged:(NSNotification *)note {
    if (note.object && note.object != self.catalog) return;
    NSString *identifier = note.userInfo[kUserInfoChannelIdKey];
    NSString *state = note.userInfo[kUserInfoChannelStateKey];
    if (!identifier.length || !state.length) return;
    /// Online means reachable without broadcasting, just as in LWChannel.isLive.
    LWChannelState value = [LWChannel channelStateForStateString:state];
    if (value == LWChannelStateUndefined) return;
    /// Catalog events already update the channel. Only a separate push needs a playback restriction.
    BOOL wasOffline = [self.offline containsObject:identifier];
    [self.offline removeObject:identifier];
    if (value == LWChannelStateOffline || value == LWChannelStateOnline) {
        if (!note.object) [self.offline addObject:identifier];
        if ([identifier isEqual:self.pending.identifier]) [self cancelSelection];
        if ([identifier isEqual:self.currentChannel.channelId]) [self stop];
    } else if ([identifier isEqual:self.currentChannel.channelId]) {
        /// The broadcast can change its badge without changing the stream or artwork.
        [self publishPlayback];
    }
    if (wasOffline != [self.offline containsObject:identifier]) [self publishAvailability];
}

/// Deliver only after the new predicate is readable, independent of catalog observer order.
- (void)publishAvailability {
    [NSNotificationCenter.defaultCenter postNotificationName:LWLivePlaybackAvailabilityDidChangeNotification object:self];
}

/// Reconcile removals even when the podcast is outside the visible filter.
- (void)loaded:(NSNotification *)note {
    if (self.catalog.lastError || !self.catalog.liveChannels) return;
    if (self.offline.count) {
        [self.offline removeAllObjects];
        [self publishAvailability];
    }
    if (self.pending && ![self currentTarget]) [self cancelSelection];
    self.artworkRevision++;
    if (!self.currentChannel) return;
    if (![self liveChannel:self.currentChannel.channelId]) [self stop];
    else [self publishPlayback];
}

- (float)initialLocalVolumeForChannel:(LWChannel *)channel {
    return self.defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourGlobal
        ? self.defaults.playerVolume : [self.defaults playerVolumeForChannelId:channel.channelId];
}

/// Persist only explicit local gain changes. Restoring a channel never rewrites another level.
- (void)setLocalVolume:(float)localVolume {
    if (!self.currentChannel || !isfinite(localVolume)) return;
    /// The stored value and mixer always use the same normalized interval.
    float level = MIN(MAX(localVolume, 0), 1);
    if (self.defaults.volumeLevelPersistenceBehaviour == LWPlayerVolumeLevelPersistenceBehaviourGlobal) {
        self.defaults.playerVolume = level;
    } else {
        [self.defaults setPlayerVolume:level forChannelId:self.currentChannel.channelId];
    }
    [super setLocalVolume:level];
}

/// Settings and both player layouts read one choice. Neither view caches preferences while hidden.
- (void)preferenceChanged:(NSNotification *)note { [self publishPlayback]; }
- (BOOL)showsSpectrumAnalyzer { return self.defaults.showsSpectrumAnalyzer; }
- (void)setShowsSpectrumAnalyzer:(BOOL)visible { self.defaults.showsSpectrumAnalyzer = visible; }
- (LWSpectrumStyle)spectrumStyle { return self.defaults.spectrumStyle; }
- (void)setSpectrumStyle:(LWSpectrumStyle)style { self.defaults.spectrumStyle = style; }

@end
