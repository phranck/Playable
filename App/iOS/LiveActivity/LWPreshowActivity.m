#import "LWPreshowActivity.h"
#import "LWAppLanguage.h"
#import "LWCardCover.h"
#import "LWChannelManager.h"
#import "LWLivePlayer.h"
#import "LWPodcastCover.h"
#import "LWPodcastPresentation.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"

/// A preshow often lasts only a quarter of an hour. Five minutes keep a wrong claim short.
static const NSTimeInterval LWPreshowLifetime = 5 * 60;
/// The system ends every card after eight hours, and no broadcast needs its memory for longer.
static const NSTimeInterval LWPreshowMemory = 8 * 60 * 60;
/// Leaves time for the playback card and the update of the system within the limit of an intent.
static const NSTimeInterval LWPreshowPatience = 20;
/// Time to read the result of a failed tap.
static const NSTimeInterval LWPreshowNoticeDuration = 10;
/// Podcast of the visible card.
static NSString *const LWPreshowCardKey = @"LWPreshowCard";
/// Dates by podcast, set when the listener swiped the card away or heard the broadcast.
static NSString *const LWPreshowSettledKey = @"LWPreshowSettled";

@implementation LWPreshowContent

- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:LWPreshowContent.class]) return NO;
    NSArray *keys = @[@"podcast", @"title", @"detail", @"steps", @"step", @"stepColor", @"since", @"sinceFormat", @"locale",
                      @"lastKnown", @"cover", @"listenTitle", @"staleDate"];
    return [[self dictionaryWithValuesForKeys:keys] isEqual:[object dictionaryWithValuesForKeys:keys]];
}

- (NSUInteger)hash { return self.podcast.hash; }

@end

/// State of a podcast on air and the time it began.
@interface LWPreshowObservation : NSObject
@property (nonatomic) LWChannelState state;
/// `nil` if the change happened while the app was not watching.
@property (nonatomic, strong, nullable) NSDate *since;
/// Last time the catalog or a report confirmed the state.
@property (nonatomic, strong) NSDate *confirmed;
@end
@implementation LWPreshowObservation
@end

/// One tap on Listen Live until its result.
@interface LWPreshowTap : NSObject
@property (nonatomic, copy) NSString *podcast;
/// Registration handed to the player, `nil` while the catalog is loading.
@property (nonatomic, copy, nullable) NSString *requested;
@property (nonatomic, copy) dispatch_block_t completion;
@end
@implementation LWPreshowTap
@end

@implementation LWPreshowActivity {
    LWChannelManager *_catalog;
    LWUserManager *_users;
    LWPodcastFavorites *_favorites;
    LWLivePlayer *_player;
    id<LWNowPlayingCovers> _loader;
    id<LWPreshowActivityDisplay> _display;
    NSUserDefaults *_defaults;
    dispatch_block_t _refresh;
    /// The selection has been read. Before that it is empty without meaning it.
    BOOL _knowsFavorites;
    /// A catalog has arrived since the app became visible.
    BOOL _watching;
    /// Last time the catalog was known to be right.
    NSDate *_confirmed;
    /// Podcasts on air by the identifier they were first seen under.
    NSMutableDictionary<NSString *, LWPreshowObservation *> *_observations;
    /// Last content on a visible card.
    LWPreshowContent *_shown;
    LWCardCover *_cover;
    /// Sources of the current cover, `nil` before the first attempt.
    NSArray *_sources;
    id<LWNowPlayingCoverRequest> _request;
    /// Invalidates callbacks of an earlier cover.
    NSUInteger _attempt;
    /// The tap being handled.
    LWPreshowTap *_tap;
    /// The result of a failed tap stays readable until then.
    NSDate *_noticeEnd;
    /// Asks for confirmation while a card is visible.
    NSTimer *_timer;
    /// Several notifications of one transition lead to a single update.
    BOOL _scheduled;
}

- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users favorites:(LWPodcastFavorites *)favorites
                         player:(LWLivePlayer *)player loader:(id<LWNowPlayingCovers>)loader
                        display:(id<LWPreshowActivityDisplay>)display coverDirectory:(NSURL *)directory
                       defaults:(NSUserDefaults *)defaults refresh:(dispatch_block_t)refresh {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _users = users;
    _favorites = favorites;
    _player = player;
    _loader = loader;
    _display = display;
    _defaults = defaults;
    _refresh = [refresh copy];
    _patience = LWPreshowPatience;
    _observations = NSMutableDictionary.new;
    _cover = [[LWCardCover alloc] initWithDirectory:directory];
    /// Nobody can report a swipe to an app that is not running.
    NSString *earlier = [defaults stringForKey:LWPreshowCardKey];
    if (earlier && ![earlier isEqual:display.podcast]) [self settleIdentifier:earlier];
    __weak LWPreshowActivity *weakSelf = self;
    display.listenHandler = ^(NSString *podcast, dispatch_block_t completion) { [weakSelf listenToIdentifier:podcast completion:completion]; };
    display.dismissHandler = ^(NSString *podcast) { [weakSelf cardDismissed:podcast]; };
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(catalogLoaded:) name:LWCatalogDidFinishLoadingNotification object:catalog];
    [center addObserver:self selector:@selector(stateReported:) name:LWPushNotificationChannelStateUpdated object:catalog];
    [center addObserver:self selector:@selector(favoritesChanged:) name:LWPodcastFavoritesDidChangeNotification object:favorites];
    for (NSNotificationName name in @[LWPlaybackDidChangeNotification, LWLivePlaybackSelectionDidChangeNotification]) {
        [center addObserver:self selector:@selector(playbackChanged:) name:name object:player];
    }
    [center addObserver:self selector:@selector(scheduleUpdate) name:LWAppLanguageDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(scheduleUpdate) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_timer invalidate];
    [_request cancel];
}

// MARK: - Events

- (void)awaitCatalog { _watching = NO; }

/// A failed request confirms nothing, so the card expires as planned.
- (void)catalogLoaded:(NSNotification *)note {
    if (_catalog.lastError || !_catalog.liveChannels) return;
    [self observeStates];
    _watching = YES;
    _confirmed = NSDate.date;
    for (LWPreshowObservation *observation in _observations.objectEnumerator) observation.confirmed = _confirmed;
    [self scheduleUpdate];
}

/// The catalog has already written the new state into the podcast. Before the first catalog it knows no podcast.
- (void)stateReported:(NSNotification *)note {
    if (!_catalog.liveChannels) return;
    [self observeStates];
    [self scheduleUpdate];
}

/// An empty selection without a listener is no answer.
- (void)favoritesChanged:(NSNotification *)note {
    _knowsFavorites = _users.currentUser != nil;
    [self scheduleUpdate];
}

/// A tap ends with the player's own report about the requested podcast.
- (void)playbackChanged:(NSNotification *)note {
    NSString *failed = note.userInfo[LWLivePlaybackFailedIdentifierKey];
    if (failed && [failed isEqual:_tap.requested]) [self failTap:_tap];
    [self scheduleUpdate];
}

- (void)cardDismissed:(NSString *)identifier {
    [self settleIdentifier:identifier];
    [self forgetCard];
    [self scheduleUpdate];
}

/// Times a change only while the catalog was up to date before it.
- (void)observeStates {
    BOOL timely = _watching && -_confirmed.timeIntervalSinceNow < LWPreshowLifetime;
    NSMutableDictionary<NSString *, LWPreshowObservation *> *observations = NSMutableDictionary.new;
    for (LWChannel *podcast in _catalog.liveChannels) {
        if (!podcast.isLive) continue;
        NSString *key = [self keyForPodcast:podcast among:_observations.allKeys] ?: podcast.channelId;
        LWPreshowObservation *observation = _observations[key];
        /// A break continues the live step and its time.
        if (!observation || [self stepForState:observation.state] != [self stepForState:podcast.state]) {
            /// Another preshow after the end of a show belongs to a new broadcast.
            if (observation.state == LWChannelStatePostShow && podcast.state == LWChannelStatePreshow) [self unsettlePodcast:podcast];
            observation = LWPreshowObservation.new;
            observation.since = timely ? NSDate.date : nil;
        }
        /// A report can arrive long after the last catalog, for example while another podcast plays in the background.
        if (observation.state != podcast.state) observation.confirmed = NSDate.date;
        observation.state = podcast.state;
        observations[key] = observation;
    }
    _observations = observations;
    [self forgetFinishedBroadcasts];
}

// MARK: - Updates

- (void)scheduleUpdate {
    if (_scheduled) return;
    _scheduled = YES;
    __weak LWPreshowActivity *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf update]; });
}

/// Keeps the card on its podcast until the broadcast is over, then offers it to the next favorite.
- (void)update {
    _scheduled = NO;
    LWChannel *playing = _player.currentChannel ? _player.currentPodcast : nil;
    if (playing && _player.status == LWPlayerStatusPlaying && playing.isLive) [self settlePodcast:playing];
    [self followTap];
    /// Without a catalog nothing is known about a card of an earlier launch, except whether its podcast plays.
    NSString *identifier = _display.podcast;
    LWChannel *podcast = [_catalog podcastWithId:identifier];
    if (identifier && ([self isPlaying:identifier] || (_catalog.liveChannels && ![self keepsPodcast:podcast]))) {
        [_display hide];
        [self forgetCard];
        identifier = nil;
    }
    /// The notice of a tap stays until its result, and a failure long enough to be read.
    if (_tap || !_confirmed || _noticeEnd.timeIntervalSinceNow > 0) return;
    if (!identifier) {
        podcast = [self nextPodcast];
        identifier = podcast.channelId;
    }
    if (!identifier) {
        [self forgetCard];
        return;
    }
    [self updateCover:podcast];
    LWPreshowContent *content = [self contentForPodcast:podcast identifier:identifier];
    if (_display.podcast && [_shown isEqual:content]) return;
    _shown = [_display showContent:content] ? content : nil;
    if (!_shown) {
        [self forgetCard];
        return;
    }
    [_defaults setObject:identifier forKey:LWPreshowCardKey];
    if (!_timer) [self startTimer];
}

/// The card stays through live and postshow. Unknown favorites are no reason to remove it.
- (BOOL)keepsPodcast:(LWChannel *)podcast {
    return podcast && [self stepForState:podcast.state] != NSNotFound &&
        (!_knowsFavorites || [podcast isFollowedInChannelIds:_favorites.channelIDs]);
}

/// The first favorite in its preshow in the order of the catalog. An outdated catalog starts no card.
- (LWChannel *)nextPodcast {
    if (!_knowsFavorites || !_watching || -_confirmed.timeIntervalSinceNow >= LWPreshowLifetime) return nil;
    for (LWChannel *podcast in _catalog.liveChannels) {
        if (podcast.state == LWChannelStatePreshow && [podcast isFollowedInChannelIds:_favorites.channelIDs] &&
            ![self isPlaying:podcast.channelId] && ![self keyForPodcast:podcast among:self.settled.allKeys]) return podcast;
    }
    return nil;
}

/// Any registration of the podcast counts, whatever the card was started under.
- (BOOL)isPlaying:(NSString *)identifier {
    NSString *connected = _player.currentChannel.channelId;
    return connected && ([connected isEqual:identifier] || [[_catalog podcastWithId:identifier] memberWithId:connected]);
}

/**
 Finds the entry of a podcast that another registration may represent by now.
 @param podcast Podcast from the catalog.
 @param identifiers Keys stored earlier.
 */
- (NSString *)keyForPodcast:(LWChannel *)podcast among:(NSArray<NSString *> *)identifiers {
    for (NSString *identifier in identifiers) {
        if ([_catalog podcastWithId:identifier] == podcast) return identifier;
    }
    return nil;
}

/// A break is part of the live show.
- (NSInteger)stepForState:(LWChannelState)state {
    switch (state) {
        case LWChannelStatePreshow: return LWPreshowStepPreshow;
        case LWChannelStateLive:
        case LWChannelStateBreak: return LWPreshowStepLive;
        case LWChannelStatePostShow: return LWPreshowStepPostshow;
        case LWChannelStateOnline:
        case LWChannelStateTest:
        case LWChannelStateOffline:
        case LWChannelStateUndefined: return NSNotFound;
    }
}

/**
 Describes the podcast in the chosen language.
 @param podcast Podcast on air.
 @param identifier Registration under which the card was or will be started.
 */
- (LWPreshowContent *)contentForPodcast:(LWChannel *)podcast identifier:(NSString *)identifier {
    LWPreshowContent *content = LWPreshowContent.new;
    content.podcast = identifier;
    content.title = podcast.podcastTitle;
    content.detail = podcast.podcastCreator;
    content.steps = @[NSLocalizedString(@"Preshow", @"Broadcast state"), NSLocalizedString(@"Live", @"Broadcast state"),
                      NSLocalizedString(@"Postshow", @"Broadcast state")];
    content.step = [self stepForState:podcast.state];
    content.stepColor = [LWPodcastCover fillForState:podcast.state dark:YES];
    LWPreshowObservation *observation = _observations[[self keyForPodcast:podcast among:_observations.allKeys] ?: @""];
    NSDate *confirmed = observation.confirmed ?: _confirmed;
    content.since = observation.since;
    content.sinceFormat = NSLocalizedStringFromTable(@"Started %@ ago", @"Playback", @"Preshow card. %@ is a running time such as 6 minutes");
    content.locale = LWAppLanguage.locale.localeIdentifier;
    NSDateFormatter *formatter = NSDateFormatter.new;
    formatter.locale = LWAppLanguage.locale;
    formatter.timeStyle = NSDateFormatterShortStyle;
    formatter.dateStyle = NSDateFormatterNoStyle;
    content.lastKnown = [NSString stringWithFormat:NSLocalizedStringFromTable(@"%1$@ at %2$@", @"Playback",
        @"Preshow card without a connection. Last known broadcast state and its time"), podcast.badgeText, [formatter stringFromDate:confirmed]];
    content.cover = _cover.name;
    content.listenTitle = NSLocalizedStringFromTable(@"Listen Live", @"Playback", @"Start live playback");
    content.staleDate = [confirmed dateByAddingTimeInterval:LWPreshowLifetime];
    return content;
}

/// Asks twice within the lifetime of a snapshot, so that one lost answer does no harm. The app is suspended in the background.
- (void)startTimer {
    __weak LWPreshowActivity *weakSelf = self;
    _timer = [NSTimer scheduledTimerWithTimeInterval:LWPreshowLifetime / 2 repeats:YES block:^(NSTimer *timer) {
        LWPreshowActivity *owner = weakSelf;
        if (owner) owner->_refresh();
    }];
}

/// Leaves nothing behind once no card is visible.
- (void)forgetCard {
    _shown = nil;
    [_timer invalidate];
    _timer = nil;
    [self discardCoverRequest];
    [_cover useArtwork:nil];
    [_defaults removeObjectForKey:LWPreshowCardKey];
}

// MARK: - Settled broadcasts

/// Entries that are still recent.
- (NSDictionary<NSString *, NSDate *> *)settled {
    NSMutableDictionary<NSString *, NSDate *> *settled = NSMutableDictionary.new;
    [[_defaults dictionaryForKey:LWPreshowSettledKey] enumerateKeysAndObjectsUsingBlock:^(NSString *identifier, NSDate *date, BOOL *stop) {
        if ([date isKindOfClass:NSDate.class] && -date.timeIntervalSinceNow < LWPreshowMemory) settled[identifier] = date;
    }];
    return settled;
}

/**
 Allows no further card for the current broadcast.
 @param identifier Registration of the podcast.
 */
- (void)settleIdentifier:(NSString *)identifier {
    NSMutableDictionary *settled = self.settled.mutableCopy;
    settled[identifier] = NSDate.date;
    [_defaults setObject:settled forKey:LWPreshowSettledKey];
}

/// Somebody who has already listened needs no reminder after Stop.
- (void)settlePodcast:(LWChannel *)podcast {
    if (![self keyForPodcast:podcast among:self.settled.allKeys]) [self settleIdentifier:podcast.channelId];
}

- (void)unsettlePodcast:(LWChannel *)podcast {
    NSMutableDictionary *settled = self.settled.mutableCopy;
    NSString *identifier = [self keyForPodcast:podcast among:settled.allKeys];
    if (!identifier) return;
    [settled removeObjectForKey:identifier];
    [_defaults setObject:settled forKey:LWPreshowSettledKey];
}

/// The next broadcast of a podcast that went off air may have a card again.
- (void)forgetFinishedBroadcasts {
    NSDictionary *stored = [_defaults dictionaryForKey:LWPreshowSettledKey];
    if (!stored.count) return;
    NSMutableDictionary *settled = self.settled.mutableCopy;
    for (NSString *identifier in settled.allKeys) {
        if (![_catalog podcastWithId:identifier].isLive) [settled removeObjectForKey:identifier];
    }
    if (![settled isEqual:stored]) [_defaults setObject:settled forKey:LWPreshowSettledKey];
}

// MARK: - Listen Live

/**
 Plays the podcast of the card the way the catalog does. The app may have been launched only for this tap.
 @param identifier Registration of the card.
 @param completion Called once the result is visible or audible.
 */
- (void)listenToIdentifier:(NSString *)identifier completion:(dispatch_block_t)completion {
    /// A second tap joins the first one.
    if ([_tap.podcast isEqual:identifier]) {
        dispatch_block_t earlier = _tap.completion;
        _tap.completion = ^{ earlier(); completion(); };
        return;
    }
    if (_tap) [self finishTap:_tap];
    LWPreshowTap *tap = LWPreshowTap.new;
    tap.podcast = identifier;
    tap.completion = completion;
    _tap = tap;
    [_display showNotice:NSLocalizedStringFromTable(@"Connecting…", @"Playback", @"Connection status") waiting:YES];
    __weak LWPreshowActivity *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(self.patience * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf tapExpired:tap];
    });
    if ([self playTap:tap]) return;
    /// The state may have changed since the app was suspended, so only a new catalog turns the tap down.
    [_catalog refreshWithCompletion:^(NSError *error) { [weakSelf catalogAnsweredTap:tap error:error]; }];
}

/**
 Hands the podcast to the player.
 @param tap Current tap.
 @returns `NO` if the catalog has nothing to play for it.
 */
- (BOOL)playTap:(LWPreshowTap *)tap {
    NSString *playable = [_player playableIdentifierForPodcast:[_catalog podcastWithId:tap.podcast]];
    if (!playable) return NO;
    /// A failure can be published before the call returns.
    tap.requested = playable;
    if (![_player requestIdentifier:playable]) return NO;
    [self scheduleUpdate];
    return YES;
}

- (void)catalogAnsweredTap:(LWPreshowTap *)tap error:(NSError *)error {
    if (_tap != tap || [self playTap:tap]) return;
    if (error || !_catalog.liveChannels) {
        [self failTap:tap];
        return;
    }
    [_display endWithNotice:NSLocalizedStringFromTable(@"Not live right now", @"Playback", @"Preshow card after a tap on a finished broadcast")];
    [self forgetCard];
    [self finishTap:tap];
}

/// Playback takes over once it no longer connects. Until then the system must not suspend the app.
- (void)followTap {
    if (_tap && [self isPlaying:_tap.podcast] && _player.status != LWPlayerStatusWaiting) [self finishTap:_tap];
}

/// A connection that is still being made has its own card by now.
- (void)tapExpired:(LWPreshowTap *)tap {
    if (_tap != tap) return;
    if ([self isPlaying:tap.podcast]) [self finishTap:tap];
    else [self failTap:tap];
}

/// The button returns for another attempt.
- (void)failTap:(LWPreshowTap *)tap {
    if (_tap != tap) return;
    [_display showNotice:NSLocalizedStringFromTable(@"Couldn’t be started", @"Playback", @"Preshow card after a failed tap") waiting:NO];
    _noticeEnd = [NSDate dateWithTimeIntervalSinceNow:LWPreshowNoticeDuration];
    _shown = nil;
    __weak LWPreshowActivity *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(LWPreshowNoticeDuration * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf scheduleUpdate];
    });
    [self finishTap:tap];
}

/// The playback card may update later in the same turn of the main queue, so the answer waits for the next one.
- (void)finishTap:(LWPreshowTap *)tap {
    _tap = nil;
    dispatch_async(dispatch_get_main_queue(), tap.completion);
}

// MARK: - Cover

- (void)discardCoverRequest {
    _attempt++;
    [_request cancel];
    _request = nil;
    _sources = nil;
}

/**
 Loads the cover once per list of sources.
 @param podcast Podcast on the card.
 */
- (void)updateCover:(LWChannel *)podcast {
    NSArray *sources = [_loader coverSourcesForChannel:podcast];
    if ([_sources isEqual:sources]) return;
    [self discardCoverRequest];
    _sources = sources;
    [self loadSource:0];
}

/**
 Tries the sources in order of quality.
 @param index Position in the list. Beyond its end the card keeps its placeholder.
 */
- (void)loadSource:(NSUInteger)index {
    if (index >= _sources.count) return;
    MPMediaItemArtwork *cached = [_loader cachedArtworkForSource:_sources[index]];
    if (cached) {
        [_cover useArtwork:cached];
        return;
    }
    NSUInteger attempt = ++_attempt;
    __weak LWPreshowActivity *weakSelf = self;
    id<LWNowPlayingCoverRequest> request = [_loader loadArtworkForSource:_sources[index] revision:_player.artworkRevision
                                                              completion:^(MPMediaItemArtwork *artwork) {
        LWPreshowActivity *owner = weakSelf;
        if (!owner || owner->_attempt != attempt) return;
        owner->_attempt++;
        owner->_request = nil;
        if (artwork) [owner->_cover useArtwork:artwork];
        else [owner loadSource:index + 1];
        [owner scheduleUpdate];
    }];
    if (_attempt == attempt) _request = request;
}

@end
