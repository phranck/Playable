#import "LWLivePlayer.h"
#import "LWPlaybackSession_Private.h"
#import "LWPlaybackAudioSession.h"
#import "LWAirPlayDestination.h"
#import "LWChannelManager.h"
#import "LWBackendSwitch.h"
#import "LWChannel+Convenience.h"

NSNotificationName const LWLivePlaybackAvailabilityDidChangeNotification = @"LWLivePlaybackAvailabilityDidChangeNotification";

NSNotificationName const LWLivePlaybackSelectionDidChangeNotification = @"LWLivePlaybackSelectionDidChangeNotification";
NSString *const LWLivePlaybackFailedIdentifierKey = @"LWLivePlaybackFailedIdentifierKey";

/// One selection stays distinct even if a later request names the same playlist and channel.
@interface LWPlaybackSelection : NSObject
/// Catalog objects can change in place. Keep the requested identity and address by value.
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSURL *url;
/// Absent during playlist validation. Once set, only an activation can commit this address.
@property (nonatomic, copy) NSURL *address;
/// Only a positive system recommendation sets this flag. Explicit selections leave it false.
@property (nonatomic) BOOL automaticResume;
/// Only the playlist request runs while the previous channel is playing.
@property (nonatomic, strong) NSURLSessionDataTask *task;
@end

@implementation LWPlaybackSelection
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
/// One request owns both playlist validation and activation. Initially `nil`.
@property (nonatomic, strong, nullable) LWPlaybackSelection *pending;
/// The current decoder's selection, initially `nil`. A switch retires it even if the decoder survives.
@property (nonatomic, strong, nullable) LWPlaybackSelection *streamSelection;
/// Set only for a playing podcast interrupted by the system, until the first decision or user action.
@property (nonatomic, copy, nullable) NSString *interruptedIdentifier;
/// The configured scene owns one adapter. Offline transports may supply a detached one.
@property (nonatomic, strong, nullable) LWPlaybackAudioSession *audioSession;
/// Belongs to the player because every stream is made afresh while the speakers stay chosen.
@property (nonatomic, strong) LWAirPlayDestination *airPlay;
/// Registration whose name and cover the players show. Initially `nil`.
@property (nonatomic, weak, nullable) LWChannel *shownLeader;
@end

@implementation LWLivePlayer

+ (instancetype)scenePlayerWithCatalog:(LWChannelManager *)catalog {
    /// A preview or unconfigured installation has no system transport.
    LWLivePlayer *player = [[self alloc] initWithCatalog:catalog defaults:NSUserDefaults.standardUserDefaults];
    return player.audioSession ? player : nil;
}

/**
 Bind the scene's audio lifetime to this player. Offline stream fixtures can supply their own adapter.
 @param handler Receives system events on the main thread without retaining the player.
 @returns An idle adapter for configured installations, or `nil` for detached transports.
 */
- (LWPlaybackAudioSession *)audioSessionWithHandler:(LWPlaybackAudioEventHandler)handler {
    if (!LWBackendSwitch.applicationId) return nil;
    return [[LWPlaybackAudioSession alloc] initWithEventHandler:handler];
}

/**
 Tests supply a destination that never reaches the network.
 @param defaults Same domain as the local audio settings.
 @returns A destination that starts on this iPhone.
 */
- (LWAirPlayDestination *)airPlayDestinationWithDefaults:(NSUserDefaults *)defaults {
    return [[LWAirPlayDestination alloc] initWithDefaults:defaults];
}

- (instancetype)initWithCatalog:(LWChannelManager *)catalog defaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _defaults = defaults;
    _offline = NSMutableSet.new;
    /// A notification queued during teardown cannot extend the lifetime of the scene.
    __weak LWLivePlayer *weakPlayer = self;
    _audioSession = [self audioSessionWithHandler:^(LWPlaybackAudioEvent event) {
        [weakPlayer handleAudioEvent:event];
    }];
    _airPlay = [self airPlayDestinationWithDefaults:defaults];
    _airPlay.routeChanged = ^{ [weakPlayer routeStreamToDestination]; };
    /// A failed catalog refresh has no authority to dismiss the player.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(loaded:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(stateChanged:) name:LWPushNotificationChannelStateUpdated object:nil];
    [center addObserver:self selector:@selector(listenersChanged:) name:LWPushNotificationChannelListenerCountUpdated object:nil];
    [center addObserver:self selector:@selector(podcastChanged:) name:LWCatalogDidRegroupNotification object:catalog];
    [center addObserver:self selector:@selector(podcastChanged:) name:LWChannelFollowerCountUpdatedNotification object:nil];
    for (NSNotificationName name in @[LWDidChangeSpectrumSettingNotification, LWDidChangeSpectrumStyleNotification]) {
        [center addObserver:self selector:@selector(preferenceChanged:) name:name object:nil];
    }
    return self;
}

- (void)dealloc {
    [_pending.task cancel];
    [self closeStream];
    [_audioSession stopWithCompletion:nil];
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

- (NSString *)playableIdentifierForPodcast:(LWChannel *)podcast {
    NSMutableArray<LWChannel *> *candidates = [podcast.members mutableCopy] ?: NSMutableArray.new;
    if (podcast.playbackChannel) [candidates insertObject:podcast.playbackChannel atIndex:0];
    LWChannel *connected = [podcast memberWithId:self.currentChannel.channelId];
    if (connected) [candidates insertObject:connected atIndex:0];
    for (LWChannel *candidate in candidates) {
        if ([self canPlayIdentifier:candidate.channelId]) return candidate.channelId;
    }
    return nil;
}

- (LWChannel *)currentPodcast {
    return [self.catalog podcastWithId:self.currentChannel.channelId] ?: self.currentChannel;
}

/// A playlist decision can leave the old stream, its clock and its metadata unchanged.
- (void)publishSelectionChange {
    [NSNotificationCenter.defaultCenter postNotificationName:LWLivePlaybackSelectionDidChangeNotification object:self];
}

/**
 Separates a failed replacement from one the listener gave up.
 @param identifier Podcast that could not take over from the current one.
 */
- (void)publishSelectionFailure:(NSString *)identifier {
    [NSNotificationCenter.defaultCenter postNotificationName:LWLivePlaybackSelectionDidChangeNotification object:self
                                                    userInfo:@{LWLivePlaybackFailedIdentifierKey: identifier}];
}

/**
 Keep the current decoder or its pending activation when the listener selects it again.
 @param identifier The current channel's identifier. Selecting it cancels any different replacement.
 @returns The joined attempt, or `nil` when the current channel has already failed.
 */
- (LWPlaybackSelection *)reuseCurrentIdentifier:(NSString *)identifier {
    if ([self.pending.identifier isEqual:identifier]) return self.pending;
    /// A rejected switch or a pause during buffering leaves the decoder available for a fresh selection.
    if (self.stream && !self.streamSelection) {
        self.streamSelection = LWPlaybackSelection.new;
        self.streamSelection.identifier = identifier;
    }
    /// A previous completion can select another podcast during notification delivery.
    LWPlaybackSelection *selection = self.streamSelection;
    /// A direct reselection can retire a playlist without changing the playing state.
    BOOL replaced = self.pending != nil;
    [self cancelSelection];
    [self releaseUnusedAudio];
    if (replaced) [self publishSelectionChange];
    return selection;
}

- (BOOL)requestIdentifier:(NSString *)identifier {
    if ([self.currentChannel.channelId isEqual:identifier] && self.status != LWPlayerStatusPaused) {
        [self reuseCurrentIdentifier:identifier];
        return YES;
    }
    return [self connectIdentifier:identifier automaticResume:NO] != nil;
}

- (LWPlaybackSelection *)selectIdentifier:(NSString *)identifier {
    if ([self.currentChannel.channelId isEqual:identifier] && (self.status == LWPlayerStatusPlaying || self.status == LWPlayerStatusWaiting)) {
        return [self canPlayIdentifier:identifier] ? [self reuseCurrentIdentifier:identifier] : nil;
    }
    return [self connectIdentifier:identifier automaticResume:NO];
}

- (LWPlayerStatus)statusForSelection:(LWPlaybackSelection *)selection {
    if (![self canPlayIdentifier:selection.identifier]) return LWPlayerStatusEnded;
    if (self.pending == selection) return LWPlayerStatusWaiting;
    if (self.streamSelection != selection || !self.stream) return LWPlayerStatusEnded;
    return self.status;
}

/**
 Validates the catalog before closing a stream. Initial starts and retries show progress immediately.
 @param identifier Requested podcast, independent of filters.
 @param automaticResume True only for a live return recommended after an interruption.
 @returns The exact attempt, even if it finishes inline, or `nil` for an invalid catalog address.
 */
- (LWPlaybackSelection *)connectIdentifier:(NSString *)identifier automaticResume:(BOOL)automaticResume {
    /// A repeated request joins the same lookup only while its catalog address still matches.
    LWChannel *channel = [self liveChannel:identifier];
    NSURL *url = channel.streamURL;
    if ([self.pending.identifier isEqualToString:identifier] && [self.pending.url isEqual:url]) return self.pending;
    if (![LWAudioStream acceptsURL:url]) return nil;
    [self cancelPlaybackIntent];
    /// A canceled selection must never regain authority when the same podcast goes live again.
    LWPlaybackSelection *selection = LWPlaybackSelection.new;
    selection.identifier = identifier;
    selection.automaticResume = automaticResume;
    selection.url = url;
    self.pending = selection;
    if (!self.currentChannel || [self.currentChannel.channelId isEqualToString:identifier] || ![LWAudioStream namesPlaylist:url]) {
        [self activateSelection:selection address:url];
        if (self.pending == selection && self.stream) [self publishSelectionChange];
        return selection;
    }

    /// A superseded first activation has no stream to preserve. Keep its selection resumable.
    BOOL displacedStart = !self.stream && self.status == LWPlayerStatusWaiting;
    /// Retire the unused start before validation can complete. The same observer must finish
    /// any output check even if the displaced system call fails or succeeds late.
    if (displacedStart) [self.audioSession releaseForPendingPlayback];
    [self.audioSession monitorPendingPlayback];
    /// The catalog and scene may outlive this request independently.
    __weak LWLivePlayer *weakPlayer = self;
    __weak LWPlaybackSelection *weakSelection = selection;
    /// The resolver may invoke its completion before it returns a cancellation handle.
    NSURLSessionDataTask *task = [self resolvePlaylist:url completion:^(NSURL *address) {
        /// Recheck both identities after any events queued ahead of the response.
        LWLivePlayer *player = weakPlayer;
        LWPlaybackSelection *request = weakSelection;
        if (!request || player.pending != request || request.address) return;
        LWChannel *target = [player currentTarget];
        request.task = nil;
        if (!target || ![LWAudioStream acceptsURL:address] || [LWAudioStream namesPlaylist:address]) {
            player.pending = nil;
            [player releaseUnusedAudio];
            [player publishSelectionFailure:request.identifier];
            return;
        }
        [player activateSelection:request address:address];
    }];
    if (self.pending == selection && !selection.address) selection.task = task;
    if (displacedStart && !selection.address && !self.stream && self.status == LWPlayerStatusWaiting &&
        (!self.pending || self.pending == selection)) [super pause];
    else if (self.pending == selection) [self publishSelectionChange];
    return selection;
}

/**
 Wait for output before opening the decoder. A replacement keeps the current stream and its clock
 until the validated target can take over. An initial start or retry immediately offers Stop.
 @param selection Snapshot of the live identifier and catalog URL.
 @param address Direct address or initial playlist accepted by the transport.
 */
- (void)activateSelection:(LWPlaybackSelection *)selection address:(NSURL *)address {
    /// A lookup may have returned a newer instance of the same broadcast.
    LWChannel *channel = [self liveChannel:selection.identifier];
    selection.address = address;
    if (!self.stream) [self prepareChannel:channel];
    /// Keep neither an abandoned selection nor the scene alive while the system is busy.
    __weak LWLivePlayer *weakPlayer = self;
    /// A retry of the same URL is still a different attempt.
    __weak LWPlaybackSelection *weakSelection = selection;
    /// Detached stream fixtures complete synchronously without accessing system audio.
    LWPlaybackAudioCompletion completion = ^(NSError *error) {
        [weakPlayer finishActivation:weakSelection error:error];
    };
    if (self.audioSession) [self.audioSession activateForPlayback:completion];
    else completion(nil);
    if (self.pending == selection && !self.stream) [self publishPlayback];
}

/**
 Commit only the latest accepted address. A stale completion cannot release another activation.
 @param selection Weak request identity, possibly gone after Stop or replacement.
 @param error The audio system's original setup failure, or `nil` for success.
 */
- (void)finishActivation:(LWPlaybackSelection *)selection error:(NSError *)error {
    if (!selection || self.pending != selection) return;
    /// Catalog objects can change in place during the asynchronous system call.
    LWChannel *channel = [self currentTarget];
    self.pending = nil;
    if (!channel || error) {
        if (self.stream) [self publishSelectionFailure:selection.identifier];
        else if (!channel) [self stop];
        else [self failPlaybackWithError:error];
        return;
    }
    self.streamSelection = selection;
    [self startChannel:channel atURL:selection.address];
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

/// Returns the latest live record only if the requested identity and catalog address still match.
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

/// Revoke asynchronous work before a cancellation or publication can invoke client code.
- (void)cancelPlaybackIntent {
    self.streamSelection = nil;
    self.interruptedIdentifier = nil;
    [self cancelSelection];
}

/// Publication can synchronously select another broadcast. Never release its activation.
- (void)releaseUnusedAudio {
    if (self.stream || self.pending || self.interruptedIdentifier) return;
    [self.audioSession stopWithCompletion:nil];
}

- (void)stop {
    [self cancelPlaybackIntent];
    [super stop];
    [self releaseUnusedAudio];
}

- (BOOL)isReactivatingAfterInterruption { return self.pending.automaticResume; }

- (void)resumeLive {
    if (self.status == LWPlayerStatusPaused || self.status == LWPlayerStatusEnded) {
        [self connectIdentifier:self.currentChannel.channelId automaticResume:NO];
    }
}

/// An explicit pause also cancels a call's resume intent when the stream is already closed.
- (void)pause {
    /// A decoder already buffering offers Stop alone. A pending activation can still be revoked.
    BOOL awaitingOutput = self.pending.address && !self.stream;
    [self cancelPlaybackIntent];
    if (self.status == LWPlayerStatusPlaying || awaitingOutput) [super pause];
    else [self publishSelectionChange];
    [self releaseUnusedAudio];
}

/**
 Halt I/O synchronously before the adapter releases the session. Only an interruption of audible
 playback can authorize a live return. The catalog is checked again when advice arrives.
 @param event Main-thread event scoped to the adapter's current attempt.
 */
- (void)handleAudioEvent:(LWPlaybackAudioEvent)event {
    if (event == LWPlaybackAudioResumeSuggested || event == LWPlaybackAudioResumeNotSuggested) {
        /// Consume the intent before reconnecting so repeated recommendations cannot start twice.
        NSString *identifier = self.interruptedIdentifier;
        self.interruptedIdentifier = nil;
        /// The adapter retires the interrupted attempt before giving advice. A new playlist can
        /// still be awaiting validation and needs its own observation until the response arrives.
        if (self.pending && !self.pending.address) [self.audioSession monitorPendingPlayback];
        if (event == LWPlaybackAudioResumeSuggested && self.status == LWPlayerStatusPaused &&
            [identifier isEqual:self.currentChannel.channelId]) {
            [self connectIdentifier:identifier automaticResume:YES];
        }
        return;
    }
    /// A selection in progress supersedes the old podcast even while its stream is still audible.
    BOOL mayResume = event == LWPlaybackAudioInterrupted && self.status == LWPlayerStatusPlaying && !self.pending;
    [self cancelPlaybackIntent];
    if (mayResume) self.interruptedIdentifier = self.currentChannel.channelId;
    if (self.status == LWPlayerStatusPlaying || self.status == LWPlayerStatusWaiting) [super pause];
    else [self publishSelectionChange];
    [self releaseUnusedAudio];
}

/**
 The failed decoder has stopped. Its audio ownership ends even if a different podcast's playlist
 is still loading. Keep that explicit request subject to the same output checks and cancellation.
 @param error The stream or activation failure, possibly `nil` at the end of a live connection.
 */
- (void)playbackFailed:(NSError *)error {
    self.streamSelection = nil;
    self.interruptedIdentifier = nil;
    if (self.pending && !self.pending.automaticResume && ![self.pending.identifier isEqual:self.currentChannel.channelId]) {
        [self.audioSession releaseForPendingPlayback];
        /// Validation can finish before a route check. Reissue that address after releasing the old I/O.
        if (self.pending.address) {
            [self activateSelection:self.pending address:self.pending.address];
            return;
        }
    } else {
        [self cancelSelection];
        [self releaseUnusedAudio];
    }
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
        if ([identifier isEqual:self.currentChannel.channelId]) [self stop];
        else if ([identifier isEqual:self.pending.identifier]) {
            [self cancelSelection];
            [self releaseUnusedAudio];
            [self publishSelectionFailure:identifier];
        }
    } else if ([identifier isEqual:self.currentChannel.channelId]) {
        /// The broadcast can change its badge without changing the stream or artwork.
        [self publishPlayback];
    }
    if (wasOffline != [self.offline containsObject:identifier]) [self publishAvailability];
}

/// Another registration can take the lead during playback. Both players then show its name and cover like the catalog.
- (void)podcastChanged:(NSNotification *)note {
    LWChannel *leader = self.currentPodcast.leader;
    if (!leader || leader == self.shownLeader) return;
    self.shownLeader = leader;
    self.artworkRevision++;
    [self publishPlayback];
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
    if (self.pending && ![self currentTarget]) {
        [self cancelSelection];
        if (self.status == LWPlayerStatusWaiting && !self.stream) [self stop];
        else [self releaseUnusedAudio];
    }
    self.artworkRevision++;
    self.shownLeader = self.currentPodcast.leader;
    if (!self.currentChannel) return;
    if (![self liveChannel:self.currentChannel.channelId]) [self stop];
    else [self publishPlayback];
}

/// The closed stream delivers nothing more. Dropping what it left makes a pause prompt and keeps it out of the next podcast.
- (void)closeStream {
    [super closeStream];
    [self.airPlay discardHeldAudio];
}

/// The speakers stay connected. Only their saved levels can differ between podcasts.
- (void)prepareChannel:(LWChannel *)channel {
    [super prepareChannel:channel];
    self.shownLeader = self.currentPodcast.leader;
    [self.airPlay adoptChannel:channel.channelId];
}

/// Move the running stream. Local output stays silent while speakers play it, and the analyzer keeps its samples.
- (void)routeStreamToDestination {
    void (^handler)(AVAudioPCMBuffer *) = self.airPlay.audioHandler;
    self.stream.audioHandler = handler;
    self.stream.localOutputSilenced = handler != nil;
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
