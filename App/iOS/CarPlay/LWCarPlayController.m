#import "LWCarPlayController.h"
#import "LWAppLanguage.h"
#import "LWArtworkLoader.h"
#import "LWChannelManager.h"
#import "LWLivePlayer.h"
#import "LWPodcastPresentation.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"
@import CarPlay;

/**
 Snapshots the original and thumbnail before the manager can replace the catalog record in place.
 `LWSources` in `LWArtworkView.m` is private to the phone view. Both use the same source order.
 @param channel Published podcast whose files may be absent or identical.
 @returns Distinct HTTPS candidates, or an empty array for a title without artwork.
 */
static NSArray<NSURL *> *LWCarPlaySources(LWChannel *channel) {
    /// A shared file should only be tried once per binding.
    NSMutableArray<NSURL *> *sources = NSMutableArray.new;
    for (NSURL *url in @[channel.coverartURL ?: NSNull.null, channel.coverartThumbnail200URL ?: NSNull.null]) {
        if ([url isKindOfClass:NSURL.class] && url.host.length && [url.scheme.lowercaseString isEqual:@"https"] && ![sources containsObject:url]) {
            [sources addObject:url];
        }
    }
    return sources.copy;
}

/// One subscription serves the current rows of one podcast across both tabs on the main queue.
@interface LWCarPlayCover : NSObject
/// Original followed by the optional thumbnail. A changed array requires a new binding.
@property (nonatomic, copy) NSArray<NSURL *> *sources;
/// Positive maximum decoded edge in physical pixels for this car.
@property (nonatomic) NSUInteger pixels;
/// Vehicle pixels per point for the decoded bitmap.
@property (nonatomic) CGFloat scale;
/// Successful catalog generation, initially the player's revision at connection.
@property (nonatomic) NSUInteger revision;
/// Only the latest visible rows may receive an image. Cancellation clears both destinations.
@property (nonatomic, copy) NSArray<CPListItem *> *rows;
/// Shared with the phone. The loader owns all caching and decoding.
@property (nonatomic, strong) LWArtworkLoader *loader;
/// Only the active source needs cancellation. Cache hits leave this empty.
@property (nonatomic, strong, nullable) LWArtworkRequest *request;
/// Initially false. Exhausted sources wait for the next successful catalog publication.
@property (nonatomic) BOOL failed;
@end

@implementation LWCarPlayCover

/// Invalidate destinations before detaching so even a late failure cannot start another source.
- (void)cancel {
    self.rows = @[];
    [self.request cancel];
    self.request = nil;
}

/**
 Wraps the loader's first decoded frame at the car's scale without changing the shared image.
 @param image Display-ready bitmap from the exact-size cache or an asynchronous transfer.
 */
- (void)display:(UIImage *)image {
    /// Both tabs can share the same bitmap even when their row positions differ.
    UIImage *cover = [UIImage imageWithCGImage:image.CGImage scale:self.scale orientation:image.imageOrientation];
    for (CPListItem *row in self.rows) [row setImage:cover];
}

/**
 Tries each source once. The loader can finish a known failure before returning its request.
 @param index Zero for the original or the next candidate after a failure.
 */
- (void)loadSourceAtIndex:(NSUInteger)index {
    if (index >= self.sources.count) {
        self.failed = YES;
        return;
    }
    /// A synchronous failure must not overwrite the fallback's cancellation handle.
    __block BOOL delivered = NO;
    /// The loader can outlive this display and all its rows.
    __weak typeof(self) weakSelf = self;
    /// The loader delivers both cache hits and decoded responses on the main queue.
    LWArtworkRequest *request = [self.loader loadURL:self.sources[index] pixels:self.pixels revision:self.revision
                                           prefetch:NO completion:^(UIImage *image) {
        /// A removed binding has no destinations, even if a test delivers a canceled reply.
        LWCarPlayCover *binding = weakSelf;
        if (delivered || !binding.rows.count) return;
        delivered = YES;
        binding.request = nil;
        if (image.CGImage) [binding display:image];
        else [binding loadSourceAtIndex:index + 1];
    }];
    if (!delivered) self.request = request;
}

/// Start only after both tabs have received selectable titles. A cached fallback avoids a new transfer.
- (void)loadIfNeeded {
    if (!self.rows.count || self.request || self.failed || self.rows.firstObject.image) return;
    /// The loader checks both candidates at the required pixel size.
    UIImage *cached = [self.loader imageForSources:self.sources pixels:self.pixels];
    if (cached.CGImage) [self display:cached];
    else [self loadSourceAtIndex:0];
}

@end

/// Selection state belongs to this display, even when another surface owns the current stream.
@interface LWCarPlayController ()
/// The manager publishes ordered channels and keeps the last successful result on failure.
@property (nonatomic, strong) LWChannelManager *catalog;
/// Session preparation can fail without a catalog publication.
@property (nonatomic, strong) LWUserManager *users;
/// Membership can change before a pending save finishes.
@property (nonatomic, strong) LWPodcastFavorites *favorites;
/// The player alone resolves addresses and owns connections.
@property (nonatomic, strong) LWLivePlayer *player;
/// The application supplies its existing loader. Tests supply a detached one.
@property (nonatomic, strong) LWArtworkLoader *artworkLoader;
/// Only the currently published podcast IDs own subscriptions. Initially empty.
@property (nonatomic, copy) NSDictionary<NSString *, LWCarPlayCover *> *covers;
/// Count the same successful publications as the player, independent of observer order.
@property (nonatomic) NSUInteger artworkRevision;
/// Cleared before completing the last tap on disconnect.
@property (nonatomic, strong, nullable) id<LWCarPlayPresenting> presentation;
/// Both copies of a playing podcast receive the same indicator, even on an inactive tab.
@property (nonatomic, copy) NSArray<CPListItem *> *items;
/// The scene supplies the maximum duration of the system's selection indicator in seconds.
@property (nonatomic) NSTimeInterval selectionTimeout;
/// Each tap owns a separate deadline even when it joins an existing playback attempt.
@property (nonatomic, strong, nullable) NSTimer *deadline;
/// Only this attempt may open Now Playing. It is absent while the player handles a synchronous request.
@property (nonatomic, strong, nullable) LWPlaybackSelection *selection;
/// CarPlay supplies one completion per tap. Release it before calling back into the system.
@property (nonatomic, copy, nullable) dispatch_block_t selectionCompletion;
@end

@implementation LWCarPlayController

- (instancetype)initWithCatalog:(LWChannelManager *)catalog
                    userManager:(LWUserManager *)users
                      favorites:(LWPodcastFavorites *)favorites
                         player:(LWLivePlayer *)player
                  artworkLoader:(LWArtworkLoader *)artworkLoader
                   presentation:(id<LWCarPlayPresenting>)presentation
               selectionTimeout:(NSTimeInterval)selectionTimeout {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _users = users;
    _favorites = favorites;
    _player = player;
    _artworkLoader = artworkLoader;
    _artworkRevision = player.artworkRevision;
    _covers = @{};
    _presentation = presentation;
    _selectionTimeout = selectionTimeout;
    /// Follower changes reorder both sections. Listener counts never change the displayed titles.
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(reload:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(reload:) name:LWPushNotificationChannelStateUpdated object:catalog];
    [center addObserver:self selector:@selector(reload:) name:LWChannelFollowerCountUpdatedNotification object:nil];
    [center addObserver:self selector:@selector(reload:) name:LWCatalogDidRegroupNotification object:catalog];
    [center addObserver:self selector:@selector(reload:) name:LWPodcastFavoritesDidChangeNotification object:favorites];
    [center addObserver:self selector:@selector(reload:) name:LWLivePlaybackAvailabilityDidChangeNotification object:player];
    [center addObserver:self selector:@selector(reload:) name:LWAppLanguageDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(playbackChanged:) name:LWPlaybackDidChangeNotification object:player];
    [center addObserver:self selector:@selector(playbackChanged:) name:LWLivePlaybackSelectionDidChangeNotification object:player];
    [self reload:nil];
    return self;
}

/// A scene can also release its controller before an outstanding selection completes.
- (void)dealloc {
    for (LWCarPlayCover *cover in _covers.allValues) [cover cancel];
    [_deadline invalidate];
    if (_selectionCompletion) _selectionCompletion();
}

- (void)disconnect {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    self.presentation = nil;
    for (LWCarPlayCover *cover in self.covers.allValues) [cover cancel];
    self.covers = @{};
    self.items = @[];
    [self finishSelectionShowingNowPlaying:NO];
}

/**
 Builds each tab up to its own vehicle limit. A favorite can be beyond the last visible Live row.
 @param note Catalog, favorite or eligibility change, or `nil` for the initial publication.
 */
- (void)reload:(NSNotification *)note {
    if (!self.presentation) return;
    /// A missing publication differs from a successful empty catalog.
    NSArray<LWChannel *> *channels = self.catalog.liveChannels;
    if ([note.name isEqual:LWCatalogDidFinishLoadingNotification] && channels && !self.catalog.lastError) self.artworkRevision++;
    /// A square cover must fit both point limits after scaling for the connected car.
    CGSize size = self.presentation.maximumImageSize;
    /// UIKit reports zero for an unspecified scale. Use one pixel per point until the next publication.
    CGFloat scale = MAX(1, self.presentation.displayScale);
    /// A missing size must never request the original at an unbounded resolution.
    NSUInteger pixels = (NSUInteger)floor(MAX(0, MIN(size.width, size.height)) * scale);
    /// Reconcile both tabs together so unfollowing cannot cancel a still-visible live cover.
    NSMutableDictionary<NSString *, LWCarPlayCover *> *covers = NSMutableDictionary.new;
    /// Local choices can precede the server's acknowledgment.
    NSSet<NSString *> *followed = self.favorites.channelIDs;
    /// The vehicle can change its limit while connected.
    NSUInteger limit = self.presentation.maximumItemCount;
    /// Preserve the order the catalog already computed for the iPhone.
    NSMutableArray<CPListItem *> *live = NSMutableArray.new;
    /// Individual items have independent handlers because membership can change between taps.
    NSMutableArray<CPListItem *> *favorites = NSMutableArray.new;
    for (LWChannel *channel in channels) {
        if (live.count >= limit && favorites.count >= limit) break;
        /// Skip playback lookups for rows that cannot appear on either tab.
        BOOL favorite = favorites.count < limit && [channel isFollowedInChannelIds:followed];
        if ((!favorite && live.count >= limit) || ![self.player playableIdentifierForPodcast:channel]) continue;
        /// Either tab can reach its limit independently.
        CPListItem *liveRow = live.count < limit ? [self itemForChannel:channel favoritesOnly:NO] : nil;
        /// Membership belongs to the current listener, even while a cover is pending.
        CPListItem *favoriteRow = favorite ? [self itemForChannel:channel favoritesOnly:YES] : nil;
        if (liveRow) [live addObject:liveRow];
        if (favoriteRow) [favorites addObject:favoriteRow];
        if (!pixels) continue;
        /// Keep both destinations together through reordering and in-place catalog changes.
        NSArray *rows = liveRow && favoriteRow ? @[liveRow, favoriteRow] : @[liveRow ?: favoriteRow];
        covers[channel.channelId] = [self coverForChannel:channel rows:rows pixels:pixels scale:scale];
    }
    for (NSString *identifier in self.covers) {
        if (self.covers[identifier] != covers[identifier]) [self.covers[identifier] cancel];
    }
    self.covers = covers;
    self.items = [live arrayByAddingObjectsFromArray:favorites];
    [self updateIndicators];
    /// A missing playable URL can leave a tab empty even while a podcast reports a live state.
    NSString *empty = NSLocalizedString(@"Live shows appear here.", @"Empty list of playable broadcasts");
    if (!channels) {
        /// The shared favorites publish after session recovery and listener changes.
        BOOL failed = self.catalog.lastError || self.users.sessionRecoveryError;
        empty = failed ? NSLocalizedString(@"Couldn’t load podcasts.", @"Initial catalog failure")
                       : NSLocalizedString(@"Loading podcasts…", @"Waiting for the catalog");
    }
    [self.presentation updateItems:live favoritesOnly:NO emptyTitle:empty];
    if (channels && !followed.count) empty = NSLocalizedString(@"No Favorites Yet", @"No followed podcasts");
    [self.presentation updateItems:favorites favoritesOnly:YES emptyTitle:empty];
    for (LWCarPlayCover *cover in self.covers.allValues) [cover loadIfNeeded];
    [self checkSelection];
}

/**
 Reuses an active subscription or the installed image only for the same podcast, sources and display size.
 @param channel Current catalog record, which may have adopted different files.
 @param rows The one or two new destinations for this podcast.
 @param pixels Positive upper bound on the decoded edge.
 @param scale Vehicle pixels per point, at least one.
 @returns A binding for the new rows, or `nil` if the podcast has no usable source.
 */
- (LWCarPlayCover *)coverForChannel:(LWChannel *)channel rows:(NSArray<CPListItem *> *)rows pixels:(NSUInteger)pixels scale:(CGFloat)scale {
    /// An unchanged identifier alone cannot validate a delayed reply.
    NSArray<NSURL *> *sources = LWCarPlaySources(channel);
    if (!sources.count) return nil;
    /// The installed rows already own the image. No additional cache is needed.
    LWCarPlayCover *cover = self.covers[channel.channelId];
    if (cover.pixels != pixels || cover.scale != scale || ![cover.sources isEqualToArray:sources]) {
        cover = LWCarPlayCover.new;
        cover.loader = self.artworkLoader;
        cover.sources = sources;
        cover.pixels = pixels;
        cover.scale = scale;
    } else {
        /// Reordering must not briefly remove a finished cover or restart a pending request.
        UIImage *installed = cover.rows.firstObject.image;
        if (installed) for (CPListItem *row in rows) [row setImage:installed];
        if (cover.revision != self.artworkRevision) cover.failed = NO;
    }
    cover.rows = rows;
    cover.revision = self.artworkRevision;
    cover.request.revision = self.artworkRevision;
    return cover;
}

/**
 Binds a row to the stable podcast ID. The handler never retains a channel, URL or scene.
 @param channel Published podcast with an eligible address.
 @param favoritesOnly `YES` also requires current membership at selection.
 @returns A distinct row for one list with a main queue selection handler.
 */
- (CPListItem *)itemForChannel:(LWChannel *)channel favoritesOnly:(BOOL)favoritesOnly {
    /// An existing row may still receive a tap after a reorder.
    NSString *identifier = channel.channelId.copy;
    /// Use the same nonempty title as the iPhone catalog.
    CPListItem *item = [[CPListItem alloc] initWithText:channel.podcastTitle detailText:nil];
    item.userInfo = identifier;
    /// The interface can keep an old item alive after the connection ends.
    __weak typeof(self) weakSelf = self;
    item.handler = ^(id<CPSelectableListItem> row, dispatch_block_t completion) {
        /// Retain the controller for this callback only.
        LWCarPlayController *controller = weakSelf;
        /// Another registration of the podcast can be on air by now.
        LWChannel *podcast = [controller.catalog podcastWithId:identifier];
        NSString *playable = [controller.player playableIdentifierForPodcast:podcast];
        if (!controller.presentation || !playable || (favoritesOnly && ![podcast isFollowedInChannelIds:controller.favorites.channelIDs])) {
            completion();
            return;
        }
        [controller selectIdentifier:playable completion:completion];
    };
    return item;
}

/**
 Only an explicit selection can start or retry playback. A repeated request joins the player's attempt.
 @param identifier Revalidated registration to connect to.
 @param completion Ends the system indicator once on readiness, cancellation, failure or expiration.
 */
- (void)selectIdentifier:(NSString *)identifier completion:(dispatch_block_t)completion {
    /// Install this tap before either the previous completion or the player can reenter the list.
    dispatch_block_t previous = [self takeSelectionCompletion];
    self.selectionCompletion = completion;
    /// The timer can outlive the connection. Expiration leaves the shared player alone.
    __weak typeof(self) weakSelf = self;
    /// A second tap can join the same request while replacing this deadline.
    NSTimer *deadline = [NSTimer scheduledTimerWithTimeInterval:self.selectionTimeout repeats:NO block:^(NSTimer *timer) {
        if (weakSelf.deadline == timer) [weakSelf finishSelectionShowingNowPlaying:NO];
    }];
    self.deadline = deadline;
    if (previous) previous();
    if (self.deadline != deadline) return;
    /// A synchronous result may already have published, disconnected or triggered another tap.
    LWPlaybackSelection *selection = [self.player selectIdentifier:identifier];
    if (self.deadline != deadline) return;
    self.selection = selection;
    if (selection) [self checkSelection];
    else [self finishSelectionShowingNowPlaying:NO];
}

/**
 Detach the tap before navigation or a system callback can reenter the controller.
 @returns The only remaining completion for this tap, or `nil` if it already finished.
 */
- (dispatch_block_t)takeSelectionCompletion {
    [self.deadline invalidate];
    self.deadline = nil;
    self.selection = nil;
    /// The caller invokes this block after installing any replacement state.
    dispatch_block_t completion = self.selectionCompletion;
    self.selectionCompletion = nil;
    return completion;
}

/**
 Finish a tap without changing playback on the phone.
 @param playing Only the selected decoder's first playing state authorizes navigation.
 */
- (void)finishSelectionShowingNowPlaying:(BOOL)playing {
    /// Navigation can synchronously disconnect the scene.
    dispatch_block_t completion = [self takeSelectionCompletion];
    if (!completion) return;
    if (playing) [self.presentation showNowPlaying];
    completion();
}

/// A later phone request can have the same identifier and URL but a different attempt.
- (void)checkSelection {
    if (!self.selection) return;
    /// Validation and activation may still be pending while the previous podcast plays.
    LWPlayerStatus status = [self.player statusForSelection:self.selection];
    if (status != LWPlayerStatusWaiting) [self finishSelectionShowingNowPlaying:status == LWPlayerStatusPlaying];
}

/// Leave the installed lists in place when only the player changes.
- (void)updateIndicators {
    /// Paused and buffering podcasts have no active playback indicator.
    NSString *playing = self.player.status == LWPlayerStatusPlaying ? self.player.currentPodcast.channelId : nil;
    for (CPListItem *item in self.items) {
        /// A volume or audience change can publish the same playback state again.
        BOOL active = [playing isEqual:item.userInfo];
        if (item.isPlaying != active) item.playing = active;
    }
}

/**
 Applies the shared session's latest transition to both tabs.
 @param note Main queue publication scoped to the injected player.
 */
- (void)playbackChanged:(NSNotification *)note {
    [self updateIndicators];
    [self checkSelection];
}

@end
