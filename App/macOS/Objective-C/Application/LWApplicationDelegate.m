//
//  Created by Frank Gregor on 07/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import CoreServices;
@import UserNotifications;

#import "LWBackendSwitch.h"
#import "LWApplicationDelegate.h"
#import "LWNotificationCoordinator.h"
#import "LWBroadcastReporter.h"
#import "LWBroadcastSubscriptions.h"
#import "LWLiveAnnouncer.h"
#import "LWLocalAnnouncer.h"
#import "LWNowPlaying.h"
#import "LWNowPlayingCoverLoader.h"
#import "LWPlayer+NowPlaying.h"
#import "LWPodcastLibrary.h"
#import "LWPushRegistration.h"
#import "LWStatusItemController.h"
#import "LWChannel.h"
#import "LWShareLink.h"
#import "LWScreenshotSession.h"
#import "LWShelfInterface.h"
#import "LWShelfWindow.h"

#import "NSAppearance+Playable.h"
#import "NSUserDefaults+Playable.h"
#import "PFUser+Playable.h"
#import "PlayableMac-Swift.h"

// How long the app waits for Parse to finish its closing saves before it quits regardless.
static const NSTimeInterval kTerminationTimeout = 3.0;

@interface LWApplicationDelegate () <UNUserNotificationCenterDelegate>
@property (nonatomic, readwrite) LWShelfInterface *shelf;

// Held for as long as the app runs, because letting go of it takes the item out of the menu bar.
@property (nonatomic, strong) LWStatusItemController *statusItemController;

// Held for as long as the app runs, because a podcast also plays with every window closed.
@property (nonatomic, strong) LWNowPlaying *nowPlaying;

/// Reports every broadcast to iCloud for the devices that follow it.
@property (nonatomic, strong) LWBroadcastReporter *broadcastReporter;

/// Whether there is a server to talk to. Without one nothing is announced and iCloud is not asked for anything.
@property (nonatomic) BOOL hasBackend;

/// The listener's selection, for the announcements. The windows read the user directly.
@property (nonatomic, strong) LWPodcastFavorites *favorites;

/// Announces broadcasts whilst Playable runs.
@property (nonatomic, strong) LWLiveAnnouncer *liveAnnouncer;

/// Asks iCloud for the pushes that also reach a closed Playable.
@property (nonatomic, strong) LWBroadcastSubscriptions *broadcastSubscriptions;

/// Registers this Mac for pushes whilst it has something to announce.
@property (nonatomic, strong) LWPushRegistration *pushRegistration;

/// Whether a guest was saved in this launch, which waits for the answer about the pushes.
@property (nonatomic) BOOL guestWasSaved;

/// Copies of the settings and the followed podcasts for the notification extension.
@property (nonatomic, strong) LWNotificationSettingsMirror *settingsMirror;
@property (nonatomic, strong) LWFollowedPodcastsMirror *podcastsMirror;
@end


// MARK: - AppDelegate

@implementation LWApplicationDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    // Before the first window is built, so nothing is ever drawn in the wrong appearance and corrected
    // afterwards.
    [NSAppearance applyApplicationAppearance];

    [self setupParse];
    [self setupNotifications];

    // Also without a window on screen, because the menu bar works from the start.
    self.shelf = LWShelfInterface.interfaceOfApp;

    self.nowPlaying = [[LWNowPlaying alloc] initWithPlayer:LWPlayer.sharedInstance loader:LWNowPlayingCoverLoader.new];

    // Before the window appears, so it does so under the policy it will live with. The other way round the
    // window came up and the app was then taken out of the Dock underneath it, which left it standing
    // there inactive and refusing to come forward until something else had been in front in between.
    [self applyApplicationPresence];

    [self openTheWindowIfItBelongsOnScreen];

    [NSNotificationCenter.defaultCenter addObserver:self
                                           selector:@selector(applyApplicationPresence)
                                               name:LWDidChangeApplicationPresenceNotification
                                             object:nil];

    let cloud = LWBroadcastCloud.new;

    // Before the channel manager, so the first list it loads is the starting point for the announcements.
    if (self.hasBackend) {
        [self setupAnnouncementsWithCloud:cloud];
    }

    [LWUserManager.sharedManager startListening];
    [LWChannelManager.sharedManager startListening];
    // LiveQuery asks for the list as well once it is connected, but it may never get there.
    [LWChannelManager.sharedManager refreshWithCompletion:nil];

    // Tells iCloud about every broadcast, and Apple then notifies the devices that follow it.
    self.broadcastReporter = [[LWBroadcastReporter alloc] initWithCatalog:LWChannelManager.sharedManager
                                                                    store:cloud
                                                                   server:LWBroadcastCloud.server
                                                                 defaults:NSUserDefaults.standardUserDefaults];

    // The silent pushes stay subscribed for now so the two can be compared whilst LiveQuery is on
    // trial. Both routes end in the same notifications, so a duplicate costs one extra refresh.
    [PFPush subscribeToChannelInBackground:LWParseRealtimeNotifications];

#if DEBUG
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"LWCaptureShots"]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [LWScreenshotSession runWithShelf:self.shelf statusItem:self.statusItemController];
        });
    }
#endif
}

- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)sender {
    __block BOOL didReply = NO;
    void (^replyToTermination)(void) = ^{
        if (didReply) {
            return;
        }
        didReply = YES;
        [NSApp replyToApplicationShouldTerminate:YES];
    };

    // Every step below waits on Parse over the network. A request that never comes back would leave
    // the app sitting in NSTerminateLater with no window and no way to quit, so the timeout answers
    // in its place and costs at most one unsaved installation.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kTerminationTimeout * NSEC_PER_SEC)), dispatch_get_main_queue(), replyToTermination);

    [PFPush unsubscribeFromChannelInBackground:LWParseRealtimeNotifications block:^(BOOL unsubscribed, NSError * _Nullable unsubscribeError) {
        if (!unsubscribed) {
            LWLogError(@"could not unsubscribe from channel '%@': %@", LWParseRealtimeNotifications, unsubscribeError.localizedDescription);
        }

        [PFUser.currentUser saveInBackgroundWithBlock:^(BOOL userSaved, NSError *userError) {
            if (!userSaved) {
                LWLogError(@"could not save the current user on termination: %@", userError.localizedDescription);
                replyToTermination();
                return;
            }

            [PFInstallation.currentInstallation saveInBackgroundWithBlock:^(BOOL installationSaved, NSError *installationError) {
                if (!installationSaved) {
                    LWLogError(@"could not save the current installation on termination: %@", installationError.localizedDescription);
                }
                replyToTermination();
            }];
        }];
    }];

    return NSTerminateLater;
}

- (void)applicationWillTerminate:(NSNotification *)aNotification {
    // Read from the window rather than noted as it is closed and opened, because this is the one moment
    // the answer is wanted and the window itself knows it.
    NSUserDefaults.standardUserDefaults.mainWindowWasOpen = self.shelf.window.isVisible;

    [LWPlayer.sharedInstance noteListening];
    [LWPlayer.sharedInstance.library finishStoring];

    [LWUserManager.sharedManager stopListening];
    [LWChannelManager.sharedManager stopListening];
}

- (void)application:(NSApplication *)application didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)deviceToken {
    let currentInstallation = PFInstallation.currentInstallation;
    [currentInstallation setDeviceTokenFromData:deviceToken];

    // Playable registers again whenever it comes to the front, mostly with the token the server already has.
    if (self.guestWasSaved && !currentInstallation.isDirty) {
        return;
    }

    [currentInstallation saveInBackgroundWithBlock:^(BOOL succeeded, NSError *error) {
        if (succeeded) {
            LWLog(@"successfully registered for push notifications with token: %@", deviceToken);
        }
        else {
            LWLog(@"registration for push notifications failed: %@", error);
        }
        [self saveGuestOnce];
    }];
}

- (void)application:(NSApplication *)application didFailToRegisterForRemoteNotificationsWithError:(NSError *)error {
    LWLog(@"didFailToRegisterForRemoteNotificationsWithError: %@", error);
    [self saveGuestOnce];
}

- (void)application:(NSApplication *)application didReceiveRemoteNotification:(NSDictionary<NSString *, id> *)userInfo {
    LWLog(@"didReceiveRemoteNotification: %@", userInfo);


    // What is shown and heard is decided elsewhere: by the notification extension, or in front by
    // -userNotificationCenter:willPresentNotification:.
    let notificationCoordinator = [LWNotificationCoordinator coordinatorWithRemoteNotification:userInfo];
    [notificationCoordinator handleRemoteNotification];
}

// MARK: - UNUserNotificationCenterDelegate

// macOS keeps a notification to itself whilst the app it belongs to is in front. A podcast going live
// is worth seeing either way, because the window is often behind something else rather than closed.
//
// This is also the one moment Playable decides what is heard of a push, because whilst it is in front the
// system asks it how the notification should be presented. The alert is asked for without a sound and the
// chosen tone is played in its place, because macOS plays its own alert sound whatever a push names.
//
// A start that Playable has already announced itself is not shown a second time.
- (void)userNotificationCenter:(UNUserNotificationCenter *)center
       willPresentNotification:(UNNotification *)notification
         withCompletionHandler:(void (^)(UNNotificationPresentationOptions options))completionHandler {
    let options = UNNotificationPresentationOptionBanner | UNNotificationPresentationOptionList;

    // What LWLiveAnnouncer made has already sounded for itself.
    if (!notification.request.trigger || !self.liveAnnouncer) {
        completionHandler(options);
        return;
    }

    let content = notification.request.content;
    dispatch_async(dispatch_get_main_queue(), ^{
        let announcement = [self.liveAnnouncer announcementForPush:content];
        if (announcement == LWAudioAnnouncementWithSound) {
            self.liveAnnouncer.playTone(LWAudioScopeFollowed);
        }
        completionHandler(announcement == LWAudioAnnouncementNone ? UNNotificationPresentationOptionNone : options);
    });
}

- (void)userNotificationCenter:(UNUserNotificationCenter *)center
didReceiveNotificationResponse:(UNNotificationResponse *)response
         withCompletionHandler:(void (^)(void))completionHandler {
    // Dismissing a notification is not a request to listen to anything.
    if ([response.actionIdentifier isEqualToString:UNNotificationDefaultActionIdentifier]) {
        [self playChannelNamedInNotificationUserInfo:response.notification.request.content.userInfo];
    }

    completionHandler();
}

// Clicking the notification is a request to listen, so the window comes up and the podcast starts on
// its own.
- (void)playChannelNamedInNotificationUserInfo:(NSDictionary<NSString *, id> *)userInfo {
    let payload = (NSDictionary<NSString *, id> *)userInfo[kRemoteNotificationPayloadKey];
    let channelId = (NSString *)payload[kUserInfoChannelIdKey];
    if (![channelId isKindOfClass:NSString.class]) {
        LWLogError(@"notification carries no channel id: %@", userInfo);
        return;
    }

    [self bringUpAndPlayChannelWithId:channelId source:@"notification"];
}

// Brings Playable up and starts the named podcast.
//
// Shared by the two ways somebody asks to listen to something specific: clicking a notification, and
// opening a share link. Either may be what launched the app, in which case no channel is loaded yet
// and the manager fetches the list before it can answer, which is why the work happens in the
// completion rather than after the call.
- (void)bringUpAndPlayChannelWithId:(NSString *)channelId source:(NSString *)source {
    [NSApp activate];
    [self.shelf openPodcast:channelId];

    [LWChannelManager.sharedManager loadChannelWithId:channelId completion:^(LWChannel *channel) {
        if (!channel) {
            LWLogError(@"%@ names a channel that is not in the list: %@", source, channelId);
            return;
        }

        // A podcast that is already playing goes on playing, whichever of its registrations was named.
        // Handed to the player, the request would pause it.
        let player = LWPlayer.sharedInstance;
        let podcast = [LWChannelManager.sharedManager podcastWithId:channelId] ?: channel;
        let sounding = player.offersPause;
        if (sounding && [podcast memberWithId:player.currentChannel.channelId]) {
            return;
        }

        // The named registration is off air whilst another one of the podcast is on, so that one is meant.
        // Where none is known to be on air, the named one is tried, because a notification can be ahead of
        // the list.
        [player setupPlayerWithChannel:(podcast.isLive && !channel.isLive ? podcast : channel)];
    }];
}

// MARK: - Share links

// Opens a shared playable.at link in Playable rather than in a browser.
//
// macOS hands the link over only when the association file on playable.at names this app, so reaching
// this method at all means both halves of the claim already agreed. What arrives is still an arbitrary
// URL, so the identifier is validated before anything is looked up with it. LWShareLink holds those
// rules, and holds them for the link Playable writes as well, so a link that is declined here is one
// the system opens in a browser. That is the right outcome rather than a failure, because the page is
// there and it says who is on air.
- (BOOL)application:(NSApplication *)application
continueUserActivity:(NSUserActivity *)userActivity
 restorationHandler:(void (^)(NSArray<id<NSUserActivityRestoring>> *restorableObjects))restorationHandler {
    if (![userActivity.activityType isEqualToString:NSUserActivityTypeBrowsingWeb]) {
        return NO;
    }

    let channelId = [LWShareLink channelIdFromURL:userActivity.webpageURL];
    if (!channelId) {
        return NO;
    }

    [self bringUpAndPlayChannelWithId:channelId source:@"share link"];

    return YES;
}

// MARK: - NSApplicationDelegate

- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)flag {
    [NSApp activateIgnoringOtherApps:YES];
    [self.shelf show:self];

    return YES;
}

// MARK: - Setup

/**
 Opens the window where it was open when Playable last quit, unless this is a login.

 Two things decide it. Somebody who closed the window and quit wants Playable in the menu bar rather than
 a window in front of what they are doing, which is what the stored state answers. And a launch at login
 opens nothing at all, whatever was stored: nobody logs in to be handed a window, and the app is in the
 menu bar waiting either way.

 What is opened comes forward, which is what an application does when somebody asks for it. Without that
 the window stood there belonging to an application nobody had activated, and where Playable lives in the
 menu bar alone a click on it does not put that right the way it would for an ordinary application.
 */
- (void)openTheWindowIfItBelongsOnScreen {
    if (!NSUserDefaults.standardUserDefaults.mainWindowWasOpen || [self wasLaunchedAtLogin]) {
        return;
    }

    [self.shelf show:self];
    [NSApp activate];
}

// Whether macOS started Playable because somebody logged in rather than because they asked for it. The
// event that starts an application says so, and it is the only place it is said.
- (BOOL)wasLaunchedAtLogin {
    let event = NSAppleEventManager.sharedAppleEventManager.currentAppleEvent;
    if (event.eventClass != kCoreEventClass || event.eventID != kAEOpenApplication) {
        return NO;
    }

    return ([event paramDescriptorForKeyword:keyAEPropData].enumCodeValue == keyAELaunchedAsLogInItem);
}

/**
 Puts Playable where the settings say it belongs.

 Two things follow from that: the Dock icon and the app switcher, which are the activation policy, and
 the menu bar item, which is here whilst this object holds one. Both are set rather than compared,
 because this runs at launch as well as on a change and there is nothing to compare against the first
 time.
 */
- (void)applyApplicationPresence {
    let presence = NSUserDefaults.standardUserDefaults.applicationPresence;

    let wantedPolicy = (presence == LWApplicationPresenceMenuBar
                        ? NSApplicationActivationPolicyAccessory
                        : NSApplicationActivationPolicyRegular);

    // Only where it actually changes. Asking for the policy the app already has still takes the app out
    // of the running order and puts it back, which costs an activation for nothing.
    if (NSApp.activationPolicy != wantedPolicy) {
        [NSApp setActivationPolicy:wantedPolicy];

        // An app that has just changed what kind of application it is has no place in the running order
        // yet, in either direction, and a window standing open belongs to an app that is not active.
        // Asked for only where there is a window, because an app with none has nothing to come forward
        // with and would be pushing itself in front of whatever the person is doing.
        if (self.shelf.window.isVisible) {
            [NSApp activate];
            [self.shelf.window makeKeyAndOrderFront:self];
        }
    }

    let wantsMenuBarItem = (presence != LWApplicationPresenceDock);
    if (wantsMenuBarItem && !self.statusItemController) {
        self.statusItemController = LWStatusItemController.new;
        return;
    }

    if (!wantsMenuBarItem && self.statusItemController) {
        [self.statusItemController removeFromMenuBar];
        self.statusItemController = nil;
    }
}

- (void)setupParse {
    self.hasBackend = LWUserManager.sharedManager.configureBackend;
    if (!self.hasBackend) return;

    if ([PFAnonymousUtils isLinkedWithUser:[PFUser currentUser]]) {
        [PFUser.currentUser fetchInBackground];
        LWLog(@"installation: %@", PFInstallation.currentInstallation);
    };
}

// Followed podcasts are announced twice over, and shown once: LiveQuery reports a start whilst Playable
// runs, and iCloud sends a push for it that also reaches a closed Playable.
- (void)setupAnnouncementsWithCloud:(LWBroadcastCloud *)cloud {
    let catalog = LWChannelManager.sharedManager;
    let users = LWUserManager.sharedManager;
    let defaults = NSUserDefaults.standardUserDefaults;
    let history = LWSharedAnnouncementHistory.new;

    self.favorites = [[LWPodcastFavorites alloc] initWithUsers:users defaults:nil];
    self.liveAnnouncer = [[LWLiveAnnouncer alloc] initWithCatalog:catalog
                                                      userManager:users
                                                        favorites:self.favorites
                                                         defaults:defaults
                                                           center:UNUserNotificationCenter.currentNotificationCenter
                                                           record:^BOOL(NSArray<NSString *> *registrations, NSString *state) {
        return [history record:registrations state:state];
    }];
    self.broadcastSubscriptions = [[LWBroadcastSubscriptions alloc] initWithCatalog:catalog
                                                                        userManager:users
                                                                          favorites:self.favorites
                                                                              store:cloud
                                                                             server:LWBroadcastCloud.server
                                                                           defaults:defaults];
    self.settingsMirror = [LWNotificationSettingsMirror mirrorWithDefaults:defaults];
    self.podcastsMirror = [LWFollowedPodcastsMirror mirrorWithCatalog:catalog favorites:self.favorites];

    // The Mac shows no number on its icon, so it needs no push for one.
    self.pushRegistration = [[LWPushRegistration alloc] initWithDefaults:defaults
                                                             application:NSApp
                                                           authorization:^(void (^completion)(UNAuthorizationStatus, UNNotificationSetting)) {
        [UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
            completion(settings.authorizationStatus, UNNotificationSettingNotSupported);
        }];
    }];

    @weakify(self);
    self.pushRegistration.didCheck = ^(BOOL wanted, BOOL counting) {
        @strongify(self);
        [self.broadcastSubscriptions updateWanted:wanted counting:counting];
    };
    self.broadcastSubscriptions.didDecide = ^(BOOL needed) {
        @strongify(self);
        [self.pushRegistration registerIfNeeded:needed];

        // Without a registration no device token arrives, and the guest would never be saved.
        if (!needed) {
            [self saveGuestOnce];
        }
    };

    [self.favorites reload];
    [self.pushRegistration update];
}

// The device token arrives again with every registration, but one save per launch is enough. Logging out
// saves its new guest by itself.
- (void)saveGuestOnce {
    if (self.guestWasSaved) {
        return;
    }

    self.guestWasSaved = YES;
    [LWUserManager.sharedManager saveAnonymousUser];
}

// The permission can change in System Settings at any time, so it is read again whenever Playable comes to
// the front.
- (void)applicationDidBecomeActive:(NSNotification *)notification {
    [self.pushRegistration update];
}

// A followed podcast reaches a closed Playable as a visible push. macOS shows none of it until the app has
// asked for permission through UNUserNotificationCenter: the types handed to
// -registerForRemoteNotificationTypes: are ignored, the device token still arrives, and every alert is then
// dropped without a word.
- (void)setupNotifications {
    let notificationCenter = UNUserNotificationCenter.currentNotificationCenter;

    // Set before the request, because a notification somebody clicked to launch the app is delivered as
    // soon as there is a delegate to take it.
    notificationCenter.delegate = self;

    [notificationCenter requestAuthorizationWithOptions:(UNAuthorizationOptionAlert | UNAuthorizationOptionSound)
                                      completionHandler:^(BOOL granted, NSError *error) {
        if (error) {
            LWLogError(@"could not ask for notification authorization: %@", error.localizedDescription);
        }

        // Somebody who refuses now may allow it later in System Settings. This Mac registers then.
        dispatch_async(dispatch_get_main_queue(), ^{
            [self.pushRegistration update];
        });
    }];
}

@end
