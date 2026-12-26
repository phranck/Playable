#import "LWNowPlayingOutput.h"
#import "LWChannel+PodcastText.h"
#import "LWEpisode.h"
#import "LWLibraryPodcast.h"
#import <MediaPlayer/MPMediaItem.h>
#import <MediaPlayer/MPNowPlayingInfoCenter.h>

/// How far the timeline of the system may be off before it is told again, in seconds.
static const NSTimeInterval kTimelineTolerance = 1;

@implementation LWNowPlaying {
    /// Both directions consult this one session, including after a failed connection.
    LWPlaybackSession<LWNowPlayingSession> *_player;
    /// Only this destination receives publications and owns command registrations.
    id<LWNowPlayingOutput> _output;
    /// Shares covers with the app's own views.
    id<LWNowPlayingCovers> _loader;
    /// A copied identity survives in-place edits. It is absent while stopped.
    NSString *_identifier;
    /// Incremented on each selection to invalidate an event even after returning to the same podcast.
    NSUInteger _selection;
    /// Last published fields, initially absent. Mixer and audience changes can repeat them.
    NSDictionary<NSString *, id> *_published;
    /// When `_published` was handed over, since then the system counts on by itself.
    NSTimeInterval _publishedAt;
    /// Last stated transport, unknown until the first selection.
    MPNowPlayingPlaybackState _state;
    /// Original and fallback for the selected channel, absent while stopped.
    NSArray *_sources;
    /// Last successful catalog generation considered for a retry, initially zero.
    NSUInteger _revision;
    /// Incremented before cancellation and delivery to invalidate queued callbacks.
    NSUInteger _attempt;
    /// Only this consumer is canceled when the cover changes. Initially absent.
    id<LWNowPlayingCoverRequest> _request;
    /// Reused across pause and live resume. Absent until a matching image arrives.
    MPMediaItemArtwork *_artwork;
}

- (instancetype)initWithPlayer:(LWPlaybackSession<LWNowPlayingSession> *)player output:(id<LWNowPlayingOutput>)output
                        loader:(id<LWNowPlayingCovers>)loader {
    self = [super init];
    if (!self) return nil;
    _player = player;
    _output = output;
    _loader = loader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:LWPlaybackDidChangeNotification object:player];
    for (NSNotificationName name in player.nowPlayingUpdates) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:name object:nil];
    }
    [self refresh:nil];
    return self;
}

/// Releasing the observer relinquishes the controls without changing the session.
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [self clearSelection];
}

/// An idle observer never clears another owner's metadata.
- (void)clearSelection {
    if (!_identifier) return;
    _identifier = nil;
    [self discardCover];
    _published = nil;
    [_output setEnabledCommands:0];
    [self setSeekHandler:nil];
    [_output setCommandHandler:nil];
    [_output setNowPlayingInfo:nil];
    [self publishState:MPNowPlayingPlaybackStateStopped];
}

/**
 Update the system from a completed session transition. Clock ticks have a separate notification.
 @param note Publication from the bound player, one of its `nowPlayingUpdates`, or `nil` for initial synchronization.
 */
- (void)refresh:(NSNotification *)note {
    /// A stopped player has no resumable item.
    NSString *identifier = self.currentIdentifier;
    if (!identifier) {
        [self clearSelection];
        return;
    }
    if (![_identifier isEqual:identifier]) {
        _identifier = identifier;
        /// Force a new subscription even if a different podcast uses the same source.
        _sources = nil;
        [self bindSelection];
    }
    [_output setEnabledCommands:_player.availableRemoteCommands];
    [self updateCover];
    [self publish];
    [self publishState:[self currentState]];
}

/// Tells one podcast or episode from every other. Absent while stopped.
- (NSString *)currentIdentifier {
    LWEpisode *episode = _player.currentEpisode;
    return episode ? [NSString stringWithFormat:@"episode %lld", episode.number] : _player.currentChannel.channelId.copy;
}

- (void)setSeekHandler:(LWSeekHandler)handler {
    if ([_output respondsToSelector:@selector(setSeekHandler:)]) [_output setSeekHandler:handler];
}

/// A connection in progress counts as playing. The next button press cancels it, and an app that
/// reports a pause would lose the media keys to another player.
- (MPNowPlayingPlaybackState)currentState {
    switch (_player.status) {
        case LWPlayerStatusPlaying:
        case LWPlayerStatusWaiting:
            return MPNowPlayingPlaybackStatePlaying;
        case LWPlayerStatusPaused:
            return MPNowPlayingPlaybackStatePaused;
        case LWPlayerStatusEnded:
            return _player.triesAgain ? MPNowPlayingPlaybackStatePlaying : MPNowPlayingPlaybackStatePaused;
        case LWPlayerStatusUndefined:
            return MPNowPlayingPlaybackStateStopped;
    }
}

/**
 States a transition once, after the item it applies to.
 @param state The transport that matches the published item.
 */
- (void)publishState:(MPNowPlayingPlaybackState)state {
    if (_state == state) return;
    _state = state;
    [_output setPlaybackState:state];
}

/// Keep queued actions scoped to one visit and evaluate them on the player's main thread.
- (void)bindSelection {
    /// A queued command must not keep the observer or its player alive.
    __weak LWNowPlaying *weakOwner = self;
    /// Repeated notifications for this channel keep the same registration.
    NSUInteger selection = ++_selection;
    MPRemoteCommandHandlerStatus (^perform)(LWRemoteCommands, NSTimeInterval) = ^(LWRemoteCommands command, NSTimeInterval position) {
        /// A detached or superseded selection has no actionable item.
        __block MPRemoteCommandHandlerStatus result = MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        /// Return the outcome of the actual transition to the caller.
        dispatch_block_t deliver = ^{
            /// Hold the observer until all synchronous playback notifications have returned.
            LWNowPlaying *owner = weakOwner;
            if (owner && owner->_selection == selection) result = [owner performCommand:command position:position];
        };
        if (NSThread.isMainThread) deliver();
        else dispatch_sync(dispatch_get_main_queue(), deliver);
        return result;
    };
    [self setSeekHandler:^(NSTimeInterval position) { return perform(LWRemoteSeek, position); }];
    [_output setCommandHandler:^(LWRemoteCommands command) { return perform(command, 0); }];
}

/**
 Recheck availability because the session can change after the event leaves the headset.
 @param command One explicit action for this selection.
 @param position The target of `LWRemoteSeek` in seconds, ignored otherwise.
 @returns Success for an accepted action, a missing item after Stop, or failure for an unavailable action.
 */
- (MPRemoteCommandHandlerStatus)performCommand:(LWRemoteCommands)command position:(NSTimeInterval)position {
    if (![_identifier isEqual:self.currentIdentifier]) return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
    /// Toggle selects the same live action that is currently available to the player views.
    LWRemoteCommands available = _player.availableRemoteCommands;
    if (!((available | _player.lateRemoteCommands) & command)) return MPRemoteCommandHandlerStatusCommandFailed;
    if (command == LWRemoteToggle) command = (available & LWRemotePause) ? LWRemotePause : LWRemotePlay;
    if (command == LWRemotePause) [_player pause];
    else if (command == LWRemoteStop) [_player stop];
    else if (command == LWRemoteSkipBack) [_player jumpTo:_player.position - LWSkipBackTime];
    else if (command == LWRemoteSkipAhead) [_player jumpTo:_player.position + LWSkipAheadTime];
    else if (command == LWRemoteSeek) [_player jumpTo:position];
    else if (command == LWRemotePlay) {
        [_player resumeLive];
        if (_player.status != LWPlayerStatusWaiting && _player.status != LWPlayerStatusPlaying) return MPRemoteCommandHandlerStatusCommandFailed;
    } else if (![_player switchPodcast:command]) return MPRemoteCommandHandlerStatusCommandFailed;
    return MPRemoteCommandHandlerStatusSuccess;
}

/// The rate describes actual audio. Only an episode has a duration and a position.
- (void)publish {
    /// Read current text even when the publication originates from a delayed image.
    if (![_identifier isEqual:self.currentIdentifier]) return;
    LWEpisode *episode = _player.currentEpisode;
    LWChannel *channel = _player.currentPodcast;
    /// Rebuild optional fields so a missing detail or cover clears the previous one.
    NSMutableDictionary *info = [@{
        MPMediaItemPropertyTitle: episode ? episode.title : channel.podcastTitle,
        MPNowPlayingInfoPropertyIsLiveStream: @(!episode),
        MPNowPlayingInfoPropertyMediaType: @(MPNowPlayingInfoMediaTypeAudio),
        MPNowPlayingInfoPropertyPlaybackRate: _player.status == LWPlayerStatusPlaying ? @1.0 : @0.0
    } mutableCopy];
    info[MPMediaItemPropertyArtist] = _player.nowPlayingDetail;
    info[MPMediaItemPropertyArtwork] = _artwork;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (episode) {
        if (_player.length > 0) info[MPMediaItemPropertyPlaybackDuration] = @(_player.length);
        /// The system counts on from the last figure by itself.
        NSNumber *last = _published[MPNowPlayingInfoPropertyElapsedPlaybackTime];
        double rate = [_published[MPNowPlayingInfoPropertyPlaybackRate] doubleValue];
        BOOL isRight = last && fabs(last.doubleValue + rate * (now - _publishedAt) - _player.position) < kTimelineTolerance;
        info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = isRight ? last : @(_player.position);
    }
    if ([_published isEqualToDictionary:info]) return;
    /// Whatever else changed, a new item begins at the exact position.
    if (episode) info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(_player.position);
    _published = info.copy;
    _publishedAt = now;
    [_output setNowPlayingInfo:_published];
}

/// Invalidate delivery before cancellation can report a result.
- (void)discardCover {
    _attempt++;
    [_request cancel];
    _request = nil;
    _artwork = nil;
    _sources = nil;
}

/// Distinct sources of the current podcast or episode, which can change without a new identifier.
- (NSArray *)currentCoverSources {
    LWEpisode *episode = _player.currentEpisode;
    if (!episode) return [_loader coverSourcesForChannel:_player.currentPodcast];
    if (![_loader respondsToSelector:@selector(coverSourcesForEpisode:ofPodcast:)]) return @[];
    return [_loader coverSourcesForEpisode:episode ofPodcast:_player.currentEpisodePodcast];
}

/// Reuse a loaded image or a pending subscription across transport and catalog updates.
- (void)updateCover {
    /// Only a new catalog publication allows retry after both sources failed.
    NSUInteger revision = _player.artworkRevision;
    if (_sources && revision == _revision) return;
    /// Preserve successful or pending work when the source list stays the same.
    NSArray *sources = self.currentCoverSources;
    _revision = revision;
    if ([_sources isEqualToArray:sources] && (_request || _artwork)) {
        _request.revision = revision;
        return;
    }
    /// A thumbnail can outlive the original it represents. Only borrow it after a replacement fails.
    BOOL replacingOriginal = _sources.count && ![_sources.firstObject isEqual:sources.firstObject];
    [self discardCover];
    _sources = sources;
    [self loadSource:0 allowCachedFallback:!replacingOriginal];
}

/**
 Prefer a decoded image from the current source before joining a shared transfer.
 @param index Zero-based source position. Exhaustion leaves the item without artwork.
 @param allowCachedFallback A catalog thumbnail can satisfy an initial attachment without a transfer.
 */
- (void)loadSource:(NSUInteger)index allowCachedFallback:(BOOL)allowCachedFallback {
    if (index >= _sources.count) return;
    /// Check each source in memory before considering a lower-priority one.
    NSUInteger limit = allowCachedFallback ? _sources.count : index + 1;
    for (NSUInteger candidate = index; candidate < limit; candidate++) {
        /// A hit for a different source cannot identify the current original.
        MPMediaItemArtwork *cached = [_loader cachedArtworkForSource:_sources[candidate]];
        if (!cached) continue;
        _artwork = cached;
        [self publish];
        return;
    }
    /// A canceled request can still have a completion waiting to run.
    NSUInteger attempt = ++_attempt;
    /// The loader can outlive every player surface.
    __weak LWNowPlaying *weakOwner = self;
    /// A cached failure can start the fallback synchronously before this call returns.
    id<LWNowPlayingCoverRequest> request = [_loader loadArtworkForSource:_sources[index] revision:_revision completion:^(MPMediaItemArtwork *artwork) {
        /// Only this attempt can publish or advance the candidate list.
        LWNowPlaying *owner = weakOwner;
        if (!owner || owner->_attempt != attempt) return;
        owner->_attempt++;
        owner->_request = nil;
        if (!artwork) {
            [owner loadSource:index + 1 allowCachedFallback:YES];
            return;
        }
        owner->_artwork = artwork;
        [owner publish];
    }];
    if (_attempt == attempt) _request = request;
}
@end
