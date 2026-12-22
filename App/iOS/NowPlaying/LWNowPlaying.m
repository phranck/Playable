#import "LWNowPlayingOutput.h"
#import "LWArtworkLoader.h"
#import "LWLivePlayer.h"
#import "LWPodcastPresentation.h"
#import <MediaPlayer/MPMediaItem.h>
#import <MediaPlayer/MPNowPlayingInfoCenter.h>

/// Bound the decoded cover when the catalog has no image to lend at any size.
static const NSUInteger LWNowPlayingPixels = 1024;
/// The catalog serves both cover variants over HTTPS.
static NSString *const LWCoverScheme = @"https";

/**
 Snapshot both candidates because a catalog refresh can update the channel in place.
 @param channel Selected broadcast with an optional original and thumbnail.
 @returns Distinct HTTPS sources in the same order as the catalog's `LWArtworkView`.
 */
static NSArray<NSURL *> *LWCoverSources(LWChannel *channel) {
    /// A shared original and thumbnail need only one attempt.
    NSMutableOrderedSet<NSURL *> *sources = NSMutableOrderedSet.new;
    for (id candidate in @[channel.coverartURL ?: NSNull.null, channel.coverartThumbnail200URL ?: NSNull.null]) {
        if (![candidate isKindOfClass:NSURL.class]) continue;
        /// Reject malformed addresses before subscribing to the shared scheduler.
        NSURL *url = candidate;
        if (url.host.length && !url.user && !url.password && [url.scheme.lowercaseString isEqual:LWCoverScheme]) [sources addObject:url];
    }
    return sources.array;
}

/**
 Keep the decoded frame independent of subsequent changes to the current podcast.
 @param image Display-ready cover from the shared loader.
 @returns Artwork whose size requests never need a second transfer.
 */
static MPMediaItemArtwork *LWMediaArtwork(UIImage *image) {
    return [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^UIImage *(CGSize size) {
        if (CGSizeEqualToSize(size, image.size) || size.width <= 0 || size.height <= 0) return image;
        return [image imageByPreparingThumbnailOfSize:size] ?: image;
    }];
}

@implementation LWNowPlaying {
    /// Both directions consult this one session, including after a failed connection.
    LWLivePlayer *_player;
    /// Only this destination receives publications and owns command registrations.
    id<LWNowPlayingOutput> _output;
    /// This subscription shares transfers with the catalog and both player views.
    LWArtworkLoader *_loader;
    /// A copied identity survives in-place edits. It is absent while stopped.
    NSString *_identifier;
    /// Incremented on each selection to invalidate an event even after returning to the same podcast.
    NSUInteger _selection;
    /// Last published fields, initially absent. Mixer and audience changes can repeat them.
    NSDictionary<NSString *, id> *_published;
    /// Original and fallback for the selected channel, absent while stopped.
    NSArray<NSURL *> *_sources;
    /// Last successful catalog generation considered for a retry, initially zero.
    NSUInteger _revision;
    /// Incremented before cancellation and delivery to invalidate queued callbacks.
    NSUInteger _attempt;
    /// Only this consumer is canceled when the cover changes. Initially absent.
    LWArtworkRequest *_request;
    /// Reused across pause and live resume. Absent until a matching image arrives.
    MPMediaItemArtwork *_artwork;
}

- (instancetype)initWithPlayer:(LWLivePlayer *)player output:(id<LWNowPlayingOutput>)output loader:(LWArtworkLoader *)loader {
    self = [super init];
    if (!self) return nil;
    _player = player;
    _output = output;
    _loader = loader;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:LWPlaybackDidChangeNotification object:player];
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
    [_output setCommandHandler:nil];
    [_output setNowPlayingInfo:nil];
}

/**
 Update the system from a completed session transition. Clock ticks have a separate notification.
 @param note Publication from the bound player, or `nil` for initial synchronization.
 */
- (void)refresh:(NSNotification *)note {
    /// A stopped player has no resumable item.
    LWChannel *channel = _player.currentChannel;
    if (!channel) {
        [self clearSelection];
        return;
    }
    if (![_identifier isEqual:channel.channelId]) {
        _identifier = channel.channelId.copy;
        /// Force a new subscription even if a different podcast uses the same URL.
        _sources = nil;
        [self bindSelection];
    }
    [_output setEnabledCommands:[self availableCommands]];
    [self updateCover:channel];
    [self publish];
}

/// Keep queued actions scoped to one visit and evaluate them on the player's main thread.
- (void)bindSelection {
    /// A queued command must not keep the observer or its player alive.
    __weak LWNowPlaying *weakOwner = self;
    /// Repeated notifications for this channel keep the same registration.
    NSUInteger selection = ++_selection;
    [_output setCommandHandler:^MPRemoteCommandHandlerStatus(LWRemoteCommands command) {
        /// A detached or superseded selection has no actionable item.
        __block MPRemoteCommandHandlerStatus result = MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
        /// Return the outcome of the actual transition to the caller.
        dispatch_block_t deliver = ^{
            /// Hold the observer until all synchronous playback notifications have returned.
            LWNowPlaying *owner = weakOwner;
            if (owner && owner->_selection == selection) result = [owner performCommand:command];
        };
        if (NSThread.isMainThread) deliver();
        else dispatch_sync(dispatch_get_main_queue(), deliver);
        return result;
    }];
}

/**
 Match the primary action in both players. Only Stop is available while connecting.
 @returns Enabled command bits, or zero when no current channel exists.
 */
- (LWRemoteCommands)availableCommands {
    if (!_player.currentChannel) return 0;
    switch (_player.status) {
        case LWPlayerStatusPlaying:
            return LWRemoteStop | LWRemotePause | LWRemoteToggle;
        case LWPlayerStatusPaused:
        case LWPlayerStatusEnded:
            if ([_player canPlayIdentifier:_identifier]) return LWRemoteStop | LWRemotePlay | LWRemoteToggle;
            return LWRemoteStop;
        case LWPlayerStatusWaiting:
            return LWRemoteStop;
        case LWPlayerStatusUndefined:
            return 0;
    }
}

/**
 Recheck availability because the session can change after the event leaves the headset.
 @param command One explicit action for this selection.
 @returns Success for an accepted action, a missing item after Stop, or failure for an unavailable action.
 */
- (MPRemoteCommandHandlerStatus)performCommand:(LWRemoteCommands)command {
    if (![_identifier isEqual:_player.currentChannel.channelId]) return MPRemoteCommandHandlerStatusNoActionableNowPlayingItem;
    /// A queued Pause can arrive on either side of the recommendation. It can still cancel
    /// automatic activation, even though the only advertised command while waiting is Stop.
    if (command == LWRemotePause && (_player.status == LWPlayerStatusPaused || _player.isReactivatingAfterInterruption)) {
        [_player pause];
        return MPRemoteCommandHandlerStatusSuccess;
    }
    /// Toggle selects the same live action that is currently available to the player views.
    LWRemoteCommands available = [self availableCommands];
    if (!(available & command)) return MPRemoteCommandHandlerStatusCommandFailed;
    if (command == LWRemoteToggle) command = (available & LWRemotePause) ? LWRemotePause : LWRemotePlay;
    if (command == LWRemotePause) [_player pause];
    else if (command == LWRemoteStop) [_player stop];
    else if (command == LWRemotePlay) {
        [_player resumeLive];
        if (_player.status != LWPlayerStatusWaiting && _player.status != LWPlayerStatusPlaying) return MPRemoteCommandHandlerStatusCommandFailed;
    } else return MPRemoteCommandHandlerStatusCommandFailed;
    return MPRemoteCommandHandlerStatusSuccess;
}

/// The rate describes actual audio. A live stream offers no duration or seek position.
- (void)publish {
    /// Read current text even when the publication originates from a delayed image.
    LWChannel *channel = _player.currentChannel;
    if (![_identifier isEqual:channel.channelId]) return;
    /// Rebuild optional fields so a missing creator or cover clears the previous one.
    NSMutableDictionary *info = [@{
        MPMediaItemPropertyTitle: channel.podcastTitle,
        MPNowPlayingInfoPropertyIsLiveStream: @YES,
        MPNowPlayingInfoPropertyMediaType: @(MPNowPlayingInfoMediaTypeAudio),
        MPNowPlayingInfoPropertyPlaybackRate: _player.status == LWPlayerStatusPlaying ? @1.0 : @0.0
    } mutableCopy];
    info[MPMediaItemPropertyArtist] = channel.podcastCreator;
    info[MPMediaItemPropertyArtwork] = _artwork;
    if ([_published isEqualToDictionary:info]) return;
    _published = info.copy;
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

/**
 Reuse a loaded image or a pending subscription across transport and catalog updates.
 @param channel Current podcast, whose URLs can change without a new identifier.
 */
- (void)updateCover:(LWChannel *)channel {
    /// Only a new catalog publication allows retry after both sources failed.
    NSUInteger revision = _player.artworkRevision;
    if (_sources && revision == _revision) return;
    /// Preserve successful or pending work when the source list stays the same.
    NSArray<NSURL *> *sources = LWCoverSources(channel);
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
 Prefer a decoded image at the current URL before joining a shared transfer.
 @param index Zero-based source position. Exhaustion leaves the item without artwork.
 @param allowCachedFallback A catalog thumbnail can satisfy an initial attachment without a transfer.
 */
- (void)loadSource:(NSUInteger)index allowCachedFallback:(BOOL)allowCachedFallback {
    if (index >= _sources.count) return;
    /// Check both cache sizes for each URL before considering a lower-priority source.
    NSUInteger limit = allowCachedFallback ? _sources.count : index + 1;
    for (NSUInteger candidate = index; candidate < limit; candidate++) {
        /// A hit for a different URL cannot identify the current original.
        NSArray<NSURL *> *source = @[_sources[candidate]];
        /// A differently sized image from the same URL also avoids another transfer.
        UIImage *cached = [_loader imageForSources:source pixels:LWNowPlayingPixels] ?: [_loader previewForSources:source];
        if (!cached) continue;
        _artwork = LWMediaArtwork(cached);
        [self publish];
        return;
    }
    /// A canceled request can still have a completion waiting to run.
    NSUInteger attempt = ++_attempt;
    /// The loader can outlive every player surface.
    __weak LWNowPlaying *weakOwner = self;
    /// A cached failure can start the fallback synchronously before this call returns.
    LWArtworkRequest *request = [_loader loadURL:_sources[index] pixels:LWNowPlayingPixels revision:_revision prefetch:NO completion:^(UIImage *image) {
        /// Only this attempt can publish or advance the candidate list.
        LWNowPlaying *owner = weakOwner;
        if (!owner || owner->_attempt != attempt) return;
        owner->_attempt++;
        owner->_request = nil;
        if (!image) {
            [owner loadSource:index + 1 allowCachedFallback:YES];
            return;
        }
        owner->_artwork = LWMediaArtwork(image);
        [owner publish];
    }];
    if (_attempt == attempt) _request = request;
}
@end
