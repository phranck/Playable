#import "LWLiveActivity.h"
#import "LWAppLanguage.h"
#import "LWCoverClouds.h"
#import "LWPodcastCover.h"
#import "LWPodcastPresentation.h"
#import <MediaPlayer/MPMediaItem.h>

/// Largest cover on the card, 132 points at three pixels each.
static const CGFloat LWCardCoverPixels = 396;
/// Hardly visible losses at about 40 KB per cover.
static const CGFloat LWCardCoverQuality = 0.85;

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
    /// Absent without an App Group.
    NSURL *_directory;
    /// Shared with the remote controls and absent while stopped.
    LWRemoteHandler _commandHandler;
    /// Current cover, absent until loaded.
    MPMediaItemArtwork *_artwork;
    /// Cover from which the file and the colors were made.
    MPMediaItemArtwork *_preparedArtwork;
    NSString *_coverName;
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
    _directory = directory;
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
    content.cover = _coverName;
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
    if (_preparedArtwork == artwork) return;
    _preparedArtwork = artwork;
    _colors = nil;
    _coverName = nil;
    if (_directory) [NSFileManager.defaultManager removeItemAtURL:_directory error:NULL];
    UIImage *image = [artwork imageWithSize:artwork.bounds.size];
    if (!image.size.width || !image.size.height) return;
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.scale = 1;
    CGSize size = CGSizeMake(LWCardCoverPixels, LWCardCoverPixels);
    /// The shorter side fills the square.
    CGFloat scale = LWCardCoverPixels / MIN(image.size.width, image.size.height);
    CGFloat width = image.size.width * scale, height = image.size.height * scale;
    CGRect frame = CGRectMake((size.width - width) / 2, (size.height - height) / 2, width, height);
    UIImage *cover = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:frame];
    }];
    _colors = [LWCoverClouds colorsForCover:cover];
    if (!_directory) return;
    /// A new name makes the extension read the new file. It must stay readable while the iPhone is locked.
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"];
    NSData *data = UIImageJPEGRepresentation(cover, LWCardCoverQuality);
    [NSFileManager.defaultManager createDirectoryAtURL:_directory withIntermediateDirectories:YES attributes:nil error:NULL];
    if ([data writeToURL:[_directory URLByAppendingPathComponent:name]
                 options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:NULL]) _coverName = name;
}

@end
