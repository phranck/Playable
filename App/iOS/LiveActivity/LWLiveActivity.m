#import "LWLiveActivity.h"
#import "LWAppLanguage.h"
#import "LWCardCover.h"
#import "LWCoverClouds.h"
#import "LWPodcastCover.h"
#import "LWPodcastPresentation.h"
#import <MediaPlayer/MPMediaItem.h>

@implementation LWLiveActivityContent

- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:LWLiveActivityContent.class]) return NO;
    NSArray *keys = @[@"podcast", @"title", @"detail", @"badge", @"badgeColor", @"listeners", @"listenersLabel", @"colors",
                      @"cover", @"startedAt", @"stoppedClock", @"primaryCommand", @"primaryTitle", @"stopTitle"];
    return [[self dictionaryWithValuesForKeys:keys] isEqual:[object dictionaryWithValuesForKeys:keys]];
}

- (NSUInteger)hash { return self.podcast.hash; }

@end

@implementation LWLiveActivity {
    LWLivePlayer *_player;
    id<LWLiveActivityDisplay> _display;
    /// Shared with the remote controls and absent while stopped.
    LWRemoteHandler _commandHandler;
    /// Current cover, absent until loaded.
    MPMediaItemArtwork *_artwork;
    /// File shared with the extension.
    LWCardCover *_cover;
    NSArray<UIColor *> *_colors;
    /// Kept while playing, because `elapsed` lags behind by up to one tick and would move the clock.
    NSDate *_startedAt;
    /// Last content on a visible card.
    LWLiveActivityContent *_shown;
    /// Several notifications of one transition lead to a single update.
    BOOL _scheduled;
}

- (instancetype)initWithPlayer:(LWLivePlayer *)player display:(id<LWLiveActivityDisplay>)display coverDirectory:(NSURL *)directory {
    self = [super init];
    if (!self) return nil;
    _player = player;
    _display = display;
    _cover = [[LWCardCover alloc] initWithDirectory:directory];
    __weak LWLiveActivity *weakSelf = self;
    display.commandHandler = ^(LWRemoteCommands command, NSString *podcast) { [weakSelf performCommand:command podcast:podcast]; };
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(playbackChanged:) name:LWPlaybackDidChangeNotification object:player];
    [center addObserver:self selector:@selector(scheduleUpdate) name:LWAppLanguageDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(appBecameActive:) name:UIApplicationDidBecomeActiveNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_display hide];
}

// MARK: - Output of the shared binding

- (void)setCommandHandler:(LWRemoteHandler)handler { _commandHandler = [handler copy]; }

/// The card reads the commands from the player when it is drawn.
- (void)setEnabledCommands:(LWRemoteCommands)commands {}
- (void)setPlaybackState:(MPNowPlayingPlaybackState)state {}

/// Names come from the player. Only the cover needs the loading that the binding already does.
- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    _artwork = info[MPMediaItemPropertyArtwork];
    [self scheduleUpdate];
}

// MARK: - Updates

/// Every break ends the current clock, even if playback continues before the next update.
- (void)playbackChanged:(NSNotification *)note {
    if (_player.status != LWPlayerStatusPlaying) _startedAt = nil;
    else if (!_startedAt) _startedAt = [NSDate dateWithTimeIntervalSinceNow:-_player.elapsed];
    [self scheduleUpdate];
}

/// Only an open app may start a card. This catches up on playback begun from the car and on a card the system
/// ended after eight hours.
- (void)appBecameActive:(NSNotification *)note {
    _shown = nil;
    [self scheduleUpdate];
}

- (void)scheduleUpdate {
    if (_scheduled) return;
    _scheduled = YES;
    __weak LWLiveActivity *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf update]; });
}

/// Shows the current state unless the card already does.
- (void)update {
    _scheduled = NO;
    if (!_player.currentChannel) {
        [_display hide];
        _shown = nil;
        [self prepareCover:nil];
        return;
    }
    [self prepareCover:_artwork];
    LWLiveActivityContent *content = [self content];
    if ([_shown isEqual:content]) return;
    _shown = [_display showContent:content] ? content : nil;
}

/**
 Runs a tap through the handler of the remote controls and shows the result before the system may suspend the app.
 @param command Pause, Play or Stop.
 @param podcast Podcast on the card. A tap that arrives after a switch changes nothing.
 */
- (void)performCommand:(LWRemoteCommands)command podcast:(NSString *)podcast {
    /// Stop releases the stored handler while it still runs.
    LWRemoteHandler handler = _commandHandler;
    if (handler && [podcast isEqual:_player.currentChannel.channelId]) handler(command);
    [self update];
}

/// Name and creator belong to the podcast, state and listeners to the connected registration.
- (LWLiveActivityContent *)content {
    LWChannel *podcast = _player.currentPodcast, *channel = _player.currentChannel;
    LWLiveActivityContent *content = LWLiveActivityContent.new;
    content.podcast = channel.channelId;
    content.title = podcast.podcastTitle;
    content.detail = podcast.podcastCreator;
    content.badge = [channel.badgeText uppercaseStringWithLocale:LWAppLanguage.locale];
    content.badgeColor = [LWPodcastCover fillForState:channel.state dark:YES];
    content.listeners = [[NSString alloc] initWithFormat:@"%ld" locale:LWAppLanguage.locale, (long)channel.listenerCount];
    content.listenersLabel = channel.audienceText;
    content.colors = _colors;
    content.cover = _cover.name;
    content.stopTitle = NSLocalizedStringFromTable(@"Stop", @"Playback", @"Stop live playback");
    LWRemoteCommands available = _player.availableRemoteCommands;
    if (available & LWRemotePause) {
        content.primaryCommand = LWRemotePause;
        content.primaryTitle = NSLocalizedStringFromTable(@"Pause", @"Playback", @"Pause live playback");
    } else if (available & LWRemotePlay) {
        content.primaryCommand = LWRemotePlay;
        content.primaryTitle = NSLocalizedStringFromTable(@"Play", @"Playback", @"Resume live playback");
    }
    switch (_player.status) {
        case LWPlayerStatusPlaying:
            content.startedAt = _startedAt;
            break;
        case LWPlayerStatusWaiting:
            content.detail = NSLocalizedStringFromTable(@"Connecting…", @"Playback", @"Connection status");
            break;
        case LWPlayerStatusEnded:
            content.detail = NSLocalizedStringFromTable(@"Connection interrupted", @"Playback", @"Live stream disconnected");
            content.stoppedClock = [self clockReading];
            break;
        case LWPlayerStatusPaused:
            content.stoppedClock = [self clockReading];
            break;
        case LWPlayerStatusUndefined:
            break;
    }
    return content;
}

/// Written like the running clock of the system, with hours only when needed.
- (NSString *)clockReading {
    long seconds = (long)_player.elapsed;
    if (seconds < 3600) return [NSString stringWithFormat:@"%ld:%02ld", seconds / 60, seconds % 60];
    return [NSString stringWithFormat:@"%ld:%02ld:%02ld", seconds / 3600, seconds / 60 % 60, seconds % 60];
}

// MARK: - Cover

/**
 Makes the colors and the shared file once per cover.
 @param artwork Current cover, or `nil` to remove the file.
 */
- (void)prepareCover:(MPMediaItemArtwork *)artwork {
    if (![_cover useArtwork:artwork]) return;
    _colors = _cover.image ? [LWCoverClouds colorsForCover:_cover.image] : nil;
}

@end
