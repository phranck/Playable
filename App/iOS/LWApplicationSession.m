#import "LWApplicationSession.h"
#import "LWAccountLiveService.h"
#import "LWArtworkLoader+NowPlaying.h"
#import "LWAudioSettingsPreferences.h"
#import "LWLiveActivity.h"
#import "LWLiveAnnouncementPolicy.h"
#import "LWLivePlayer+NowPlaying.h"
#import "LWLocalAnnouncer.h"
#import "LWNowPlaying.h"
#import "LWPreshowActivity.h"
#import "LWUserManager.h"
#import "PFUser+Podlive.h"
#import "Macros.h"
#import "Playable-Swift.h"

@implementation LWApplicationSession {
    /// Active scenes own their delegates. The session must never keep a detached display alive.
    NSHashTable<NSObject *> *_displays;
    /// Prevents concurrent guest preparation while the foreground moves between displays.
    BOOL _preparing;
    /// The catalog reports changes. False until the first foreground entry has prepared the session.
    BOOL _listening;
    /// Listening ended with a pause while every display was hidden, so playback may resume it.
    BOOL _pausedListening;
    /// Created once for a configured app. Isolated sessions never register system controls.
    LWNowPlaying *_nowPlaying;
    /// Owns the Live Activity and gives it the same cover and commands as the system controls.
    LWNowPlaying *_liveActivity;
    /// Owns the card of a favorite in its preshow. Isolated sessions never reach the system.
    LWPreshowActivity *_preshowActivity;
    /// Announces broadcasts for a configured app. Isolated sessions never reach the notification center.
    LWLocalAnnouncer *_announcer;
    /// A car-only launch never creates account forms or touches the phone's session adapter.
    LWAccountSession *_accountSession;
}

LW_SINGLETON(sharedSession)

/// Only a configured installation may attach an audio session or contact the catalog.
- (instancetype)initSingleton {
    /// Either scene can be first at launch.
    LWUserManager *users = LWUserManager.sharedManager;
    /// The player observes this same manager even before its first publication.
    LWChannelManager *catalog = LWChannelManager.sharedManager;
    /// A missing configuration leaves the app offline.
    LWLivePlayer *player = [users configureBackend] ? [LWLivePlayer scenePlayerWithCatalog:catalog] : nil;
    self = [self initWithCatalog:catalog userManager:users player:player defaults:NSUserDefaults.standardUserDefaults];
    if (!self || !player) return self;
    _nowPlaying = [[LWNowPlaying alloc] initWithPlayer:player loader:LWArtworkLoader.shared];
    LWLiveActivity *activity = [[LWLiveActivity alloc] initWithPlayer:player display:LWLiveActivityCenter.new
                                                       coverDirectory:LWLiveActivityCenter.coverDirectory];
    _liveActivity = [[LWNowPlaying alloc] initWithPlayer:player output:activity loader:LWArtworkLoader.shared];
    /// Created after the playback card, which must exist before a tap on Listen Live is settled.
    __weak LWApplicationSession *weakSelf = self;
    _preshowActivity = [[LWPreshowActivity alloc] initWithCatalog:catalog userManager:users favorites:_favorites player:player
                                                          loader:LWArtworkLoader.shared display:LWPreshowActivityCenter.new
                                                  coverDirectory:LWPreshowActivityCenter.coverDirectory
                                                        defaults:NSUserDefaults.standardUserDefaults
                                                         refresh:^{ [weakSelf refreshCatalog]; }];
    /// The policy reads the saved modes again for every report, so the settings need no connection to it.
    LWAudioSettingsPreferences *preferences = [[LWAudioSettingsPreferences alloc] initWithDefaults:NSUserDefaults.standardUserDefaults preview:nil];
    _announcer = [[LWLocalAnnouncer alloc] initWithCatalog:catalog userManager:users favorites:_favorites
                                                    policy:[[LWLiveAnnouncementPolicy alloc] initWithPreferences:preferences]
                                                    center:UNUserNotificationCenter.currentNotificationCenter];
    return self;
}

- (instancetype)initWithCatalog:(LWChannelManager *)catalog userManager:(LWUserManager *)users
                         player:(LWLivePlayer *)player defaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _users = users;
    _player = player;
    _favorites = [[LWPodcastFavorites alloc] initWithUsers:users defaults:defaults];
    player.favorites = _favorites;
    if (player) [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(playbackChanged:)
                                                           name:LWPlaybackDidChangeNotification object:player];
    _displays = NSHashTable.weakObjectsHashTable;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(recovered:)
                                              name:LWUserSessionRecoveredNotification object:nil];
    return self;
}

- (LWAccountSession *)accountSession {
    if (!_accountSession && self.player) {
        /// The session retains its service.
        LWAccountLiveService *service = [[LWAccountLiveService alloc] initWithUsers:self.users favorites:self.favorites];
        _accountSession = service.accountSession;
    }
    return _accountSession;
}

- (void)setVisible:(BOOL)visible forDisplay:(NSObject *)display {
    if (!self.player || [_displays containsObject:display] == visible) return;
    if (!visible) {
        [_displays removeObject:display];
        if (_displays.count) return;
        [_announcer suspend];
        _pausedListening = NO;
        if (!_listening || !self.isPlaying) [self stopListening];
        return;
    }
    [_displays addObject:display];
    /// Nothing was reported while every display was hidden.
    if (_displays.count == 1) {
        [_announcer awaitCatalog];
        [_preshowActivity awaitCatalog];
    }
    if (_preparing || self.users.isRecoveringSession) return;
    if (self.users.sessionRecoveryError) {
        [self.users retrySessionRecovery];
        return;
    }
    if (_displays.count > 1) return;
    _preparing = YES;
    [self.users prepareSessionWithCompletion:^(NSError *error) {
        self->_preparing = NO;
        if (!self->_displays.count) return;
        if (error && [self.users recoverFromInvalidSessionError:error]) return;
        /// A failed first save must recover before the public catalog can load.
        if (self.users.sessionRecoveryError) return;
        [NSNotificationCenter.defaultCenter postNotificationName:LWChannelSubscriptionUpdatedNotification object:nil];
        [self refreshCatalog];
    }];
}

/// A connection in progress counts, so that a change of podcast never interrupts the reports.
- (BOOL)isPlaying {
    return self.player.status == LWPlayerStatusPlaying || self.player.status == LWPlayerStatusWaiting;
}

- (void)stopListening {
    _listening = NO;
    [self.catalog stopListening];
}

/**
 Keeps listeners and live favorites in the system player current while the phone is locked. The app only runs
 there during playback, so a pause ends the connection.
 @param note Transition of the shared player.
 */
- (void)playbackChanged:(NSNotification *)note {
    if (_displays.count) return;
    if (_listening && !self.isPlaying) {
        _pausedListening = YES;
        [self stopListening];
    } else if (_pausedListening && self.isPlaying) {
        _pausedListening = NO;
        _listening = YES;
        [self.catalog startListening];
    }
}

/**
 Recovery can outlive the requesting display. Only a visible scene needs a subscription.
 @param note Successful guest save or session replacement on the main queue.
 */
- (void)recovered:(NSNotification *)note {
    [self refreshCatalog];
}

- (void)refreshCatalog {
    if (!_displays.count || _preparing || self.users.isRecoveringSession || self.users.sessionRecoveryError) return;
    _listening = YES;
    [self.catalog startListening];
    [self.catalog refreshWithCompletion:nil];
}
@end
