//
//  Created by Frank Gregor on 07/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@import CoreServices;
@import UserNotifications;

#import "LWBackendSwitch.h"
#import "LWApplicationDelegate.h"
#import "LWChannelGridFlowLayout.h"
#import "LWImageCache.h"
#import "LWChannelGridViewController.h"
#import "LWPlayerView.h"
#import "LWApplicationViewController.h"
#import "LWNotificationCoordinator.h"
#import "LWBroadcastReporter.h"
#import "LWBroadcastSubscriptions.h"
#import "LWLiveAnnouncer.h"
#import "LWLocalAnnouncer.h"
#import "LWNowPlaying.h"
#import "LWNowPlayingCoverLoader.h"
#import "LWPlayer+NowPlaying.h"
#import "LWPushRegistration.h"
#import "LWStatusItemController.h"
#import "LWChannel.h"
#import "LWShareLink.h"
#import "LWPreferencesGeneral.h"
#import "LWPreferencesAppearance.h"
#import "LWPreferencesAudio.h"
#import "LWShelfCatalog.h"
#import "LWShelfPages.h"
#import "LWShelfCommands.h"
#import "LWShelfPlayerView.h"
#import "LWShelfSettings.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"

#import "NSAppearance+Playable.h"
#import "NSApplication+MainMenu.h"
#import "NSUserDefaults+Playable.h"
#import "NSViewController+Playable.h"
#import "NSWindow+Playable.h"
#import "PFUser+Playable.h"
#import "PlayableMac-Swift.h"

// How long the app waits for Parse to finish its closing saves before it quits regardless.
static const NSTimeInterval kTerminationTimeout = 3.0;

// Opens the shelf in place of the grid until it becomes the only interface.
static NSString *const kShelfInterfaceKey = @"LWShelfInterface";

// The name the shelf window keeps its place under.
static NSString *const kShelfWindowName = @"Shelf";

@interface LWApplicationDelegate () <UNUserNotificationCenterDelegate>
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) LWApplicationViewController *appViewController;

/// The keys and the menu of the shelf, or `nil` with the old interface.
@property (nonatomic, strong) LWShelfCommands *shelfCommands;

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


#if DEBUG
#pragma mark - Screenshot session

// The one thing the session needs that the menu bar item keeps to itself. Declared here rather than
// made public, because opening the panel from outside is not something the app does.
@interface LWStatusItemController (ScreenshotSession)
- (void)toggleThePanel:(id)sender;
@end

@interface LWChannelGridViewController (ScreenshotSession) <NSCollectionViewDelegate>
@end

@interface LWPlayerView (ScreenshotSession)
@property (nonatomic, readonly) LWChannel *channel;
@end

// Temporary only in the sense that it never ships: the whole block is Debug and only runs when the app
// is launched with -LWCaptureShots YES, which is what Scripts/screenshots/capture.py does. It puts the
// app into each state a store picture is made from and waits, between them, for the picture to be taken.
//
// The two sides talk over standard output and a signal. A file would be easier and does not work,
// because this app is sandboxed: it cannot write where another process may read it.
static volatile sig_atomic_t _shotWasTaken = 0;

static void LWListenForTheShutter(void) {
    signal(SIGUSR1, SIG_IGN);

    let source = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
    dispatch_source_set_event_handler(source, ^{ _shotWasTaken = 1; });
    dispatch_resume(source);
}

// Waiting, whilst holding the app in front. Everything in this session is photographed, and a window
// that spends the wait behind a terminal is a window macOS stops keeping up to date, so what comes back
// is a stale picture or an empty one. Rather than reaching for the front at the last moment, the app
// stays there for the whole run.
static void LWSpin(NSTimeInterval seconds) {
    let deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    var lastActivation = 0.0;

    while (deadline.timeIntervalSinceNow > 0) {
        let now = NSDate.timeIntervalSinceReferenceDate;
        if (now - lastActivation > 1.0) {
            [NSApp activateIgnoringOtherApps:YES];
            lastActivation = now;
        }

        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}

static void LWAnnounceShot(NSString *state, NSInteger windowNumber) {
    _shotWasTaken = 0;

    fprintf(stdout, "LWSHOT %s %ld\n", state.UTF8String, (long)windowNumber);
    fflush(stdout);

    // The run loop keeps turning whilst the picture is taken, because a window that stops drawing is
    // caught mid animation.
    let deadline = [NSDate dateWithTimeIntervalSinceNow:30.0];
    while (!_shotWasTaken && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}

// A covered window hands back whatever was last composited into it, and a window that is not the key
// one is drawn as a window nobody is using: grey title bar, faded controls. So the app is brought to
// the front and the window made key, and that is checked rather than assumed, because an application
// launched from a terminal is not active to begin with and one call does not always settle it.
static void LWShowThenAnnounce(NSWindow *window, NSString *state) {
    for (NSUInteger attempt = 0; attempt < 12; attempt++) {
        [NSApp activateIgnoringOtherApps:YES];
        [window orderFrontRegardless];
        [window makeKeyAndOrderFront:nil];
        [window displayIfNeeded];
        LWSpin(0.3);

        if (NSApp.isActive && window.isKeyWindow) {
            break;
        }
    }

    // A panel that does not take the keyboard can never be key, and it is drawn the same either way, so
    // this says what happened rather than insisting on it.
    fprintf(stdout, "LWSHOT-INFO %s active %d key %d\n",
            state.UTF8String, NSApp.isActive, window.isKeyWindow);
    fflush(stdout);

    LWSpin(0.6);
    LWAnnounceShot(state, window.windowNumber);
}
#endif


// MARK: - AppDelegate

@implementation LWApplicationDelegate

- (void)applicationDidFinishLaunching:(NSNotification *)aNotification {
    // Before the first window is built, so nothing is ever drawn in the wrong appearance and corrected
    // afterwards.
    [NSAppearance applyApplicationAppearance];

    [self setupParse];
    [self setupNotifications];
    [self setupCatalog];

    [NSApp populateMainMenu];

    self.nowPlaying = [[LWNowPlaying alloc] initWithPlayer:LWPlayer.sharedInstance loader:LWNowPlayingCoverLoader.new];

    // Before the window, so it is built under the policy it will live with. The other way round the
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
            [self runShotSession];
        });
    }
#endif
}

#if DEBUG
// Every state the store pictures are made from, in one run. What differs between runs, the appearance
// and the greyscale setting, arrives as launch arguments, so nothing here writes into the settings.
- (void)runShotSession {
    LWListenForTheShutter();

    [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    [NSApp activateIgnoringOtherApps:YES];
    [self populateMainWindow];

    // Above everything else for the length of the session. Nothing may end up in front of what is being
    // photographed, and nothing may push it into the background whilst it waits.
    self.window.level = NSFloatingWindowLevel;

    // Five podcasts across: five of 156 points, four gaps of 16, and the grid's own inset of 10 either
    // side. The numbers come from LWChannelGridFlowLayout.
    let size = NSMakeSize((5 * 156.0) + (4 * 16.0) + (2 * 10.0), 860.0);
    let screen = NSScreen.mainScreen.visibleFrame;
    [self.window setFrame:NSMakeRect(NSMidX(screen) - size.width / 2, NSMidY(screen) - size.height / 2, size.width, size.height)
                  display:YES];
    [self.window makeKeyAndOrderFront:nil];

    let prefix = [NSUserDefaults.standardUserDefaults stringForKey:@"LWShotPrefix"] ?: @"shot";

    // The podcasts are asked for and waited on. A fixed delay photographs an empty grid on a cold start.
    __block BOOL channelsArrived = NO;
    [LWChannelManager.sharedManager updateWithCompletion:^{ channelsArrived = YES; }];

    let deadline = [NSDate dateWithTimeIntervalSinceNow:60.0];
    while (!channelsArrived && deadline.timeIntervalSinceNow > 0) {
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    }

    fprintf(stdout, "LWSHOT-INFO server %s channels %lu live %lu\n",
            LWBackendSwitch.serverUrl.UTF8String,
            (unsigned long)[LWChannelManager.sharedManager channelsForCurrentFilterCriteria].count,
            (unsigned long)LWChannelManager.sharedManager.liveChannels.count);
    fflush(stdout);

    [self warmTheImageCache];

    LWShowThenAnnounce(self.window, [prefix stringByAppendingString:@"-grid"]);

    [self shotDetailView:prefix];
    [self shotPlayer:prefix];
    [self shotInactiveWindow:prefix];
    [self shotPanel:prefix];
    [self shotSettings:prefix];

    [LWPlayer.sharedInstance stop];
    exit(0);
}

// Which podcast the opened view shows. Named rather than taken by position, so the picture shows the
// same one whatever else happens to be live at the time.
static NSString *const kShotDetailPodcastName = @"Der Weisheit";

// Where that podcast stands in the grid, or nothing where it is not in the list at all.
- (NSIndexPath *)indexPathOfChannelNamed:(NSString *)name inGrid:(LWChannelGridViewController *)grid {
    let sections = (NSDictionary<NSNumber *, NSArray<LWChannel *> *> *)[grid valueForKeyPath:@"content.channels"];

    for (NSNumber *section in sections) {
        let channels = sections[section];
        for (NSUInteger index = 0; index < channels.count; index++) {
            if ([channels[index].name isEqualToString:name]) {
                return [NSIndexPath indexPathForItem:index inSection:section.integerValue];
            }
        }
    }

    return nil;
}

// One podcast opened up, which is the path a click on a cover takes.
- (void)shotDetailView:(NSString *)prefix {
    LWChannelGridViewController *grid = [self.appViewController valueForKey:@"gridViewController"];
    NSCollectionView *collectionView = [grid valueForKey:@"collectionView"];
    if (!collectionView || collectionView.numberOfSections == 0) {
        return;
    }

    let indexPath = [self indexPathOfChannelNamed:kShotDetailPodcastName inGrid:grid] ?: [NSIndexPath indexPathForItem:0 inSection:0];
    [collectionView selectItemsAtIndexPaths:[NSSet setWithObject:indexPath] scrollPosition:NSCollectionViewScrollPositionTop];
    [grid collectionView:collectionView didSelectItemsAtIndexPaths:[NSSet setWithObject:indexPath]];
    LWSpin(2.0);

    // The opened view shows a larger cover than the grid does, and that one comes off the network the
    // first time it is asked for. Waited for rather than guessed at, or the picture is taken of an empty
    // square.
    [self waitForDetailCoverAtIndexPath:indexPath inCollectionView:collectionView];

    // Temporary, for the report that the offline heading stands in the middle of an opened live
    // podcast: the three frames that decide where each of them lands.
    {
        let layout = collectionView.collectionViewLayout;
        let selected = [layout layoutAttributesForItemAtIndexPath:indexPath];
        let offlineHeader = [layout layoutAttributesForSupplementaryViewOfKind:NSCollectionElementKindSectionHeader
                                                                  atIndexPath:[NSIndexPath indexPathForItem:0 inSection:1]];
        let detail = [layout layoutAttributesForSupplementaryViewOfKind:LWCollectionElementKindItemDetail atIndexPath:indexPath];
        fprintf(stdout, "LWSHOT-INFO selected %s | offline header %s (zIndex %ld) | detail %s (zIndex %ld)\n",
                NSStringFromRect(selected.frame).UTF8String,
                NSStringFromRect(offlineHeader.frame).UTF8String, (long)offlineHeader.zIndex,
                NSStringFromRect(detail.frame).UTF8String, (long)detail.zIndex);
        fflush(stdout);
    }

    LWShowThenAnnounce(self.window, [prefix stringByAppendingString:@"-detail"]);

    [grid performSelector:@selector(collapseOpenDetailView)];
    LWSpin(1.5);
}

// Every cover the pictures will show, fetched before the first shutter. The run works in a container of
// its own, so nothing is cached to begin with, and a picture taken whilst the images are still coming
// shows empty squares.
//
// Both sizes are fetched: the grid draws one, and the opened view draws a larger one of its own.
- (void)warmTheImageCache {
    let manager = LWChannelManager.sharedManager;
    let sections = [manager channelsForCurrentFilterCriteria];

    NSMutableArray<NSURL *> *urls = NSMutableArray.new;
    for (NSNumber *section in sections) {
        for (LWChannel *channel in sections[section]) {
            if (channel.coverartThumbnail200URL) {
                [urls addObject:channel.coverartThumbnail200URL];
            }
        }
    }

    __block NSUInteger arrived = 0;
    let wanted = urls.count;
    let placeholder = NSImage.new;

    for (NSURL *url in urls) {
        [NSImage loadFromURL:url
            placeholderImage:placeholder
             prefetchHandler:^(NSImage *cached) { }
             fetchCompletion:^(NSImage *fetched, BOOL wasCached) { arrived++; }];
    }

    // Long enough for a few hundred covers on a slow connection, and it moves on as soon as they are in.
    let deadline = [NSDate dateWithTimeIntervalSinceNow:90.0];
    while (arrived < wanted && deadline.timeIntervalSinceNow > 0) {
        LWSpin(0.3);
    }

    fprintf(stdout, "LWSHOT-INFO covers %lu of %lu\n", (unsigned long)arrived, (unsigned long)wanted);
    fflush(stdout);
}

// Whether the opened view has its cover yet, asked of the view itself.
- (void)waitForDetailCoverAtIndexPath:(NSIndexPath *)indexPath inCollectionView:(NSCollectionView *)collectionView {
    let deadline = [NSDate dateWithTimeIntervalSinceNow:20.0];

    while (deadline.timeIntervalSinceNow > 0) {
        let detail = [collectionView supplementaryViewForElementKind:LWCollectionElementKindItemDetail atIndexPath:indexPath];
        let coverart = (NSImageView *)[detail valueForKey:@"coverart"];

        if (coverart.image) {
            fprintf(stdout, "LWSHOT-INFO detail cover arrived\n");
            fflush(stdout);
            return;
        }

        LWSpin(0.3);
    }

    fprintf(stdout, "LWSHOT-INFO detail cover never arrived\n");
    fflush(stdout);
}

// The bar, with the sound all the way down. The analyser still moves, because it watches the sound
// before the volume reaches it.
- (void)shotPlayer:(NSString *)prefix {
    let live = LWChannelManager.sharedManager.liveChannels.firstObject;
    if (!live) {
        return;
    }

    LWPlayer.sharedInstance.volume = 0.0;
    [LWPlayer.sharedInstance setupPlayerWithChannel:live];

    // Waited on rather than counted out: the bar fills itself when the podcast actually starts, and how
    // long that takes is a matter of the stream rather than of the machine.
    let deadline = [NSDate dateWithTimeIntervalSinceNow:40.0];
    while (LWPlayer.sharedInstance.status != LWPlayerStatusPlaying && deadline.timeIntervalSinceNow > 0) {
        LWSpin(0.3);
    }

    LWPlayer.sharedInstance.volume = 0.0;
    LWSpin(6.0);

    LWPlayerView *content = [(id)self.playerViewController valueForKey:@"contentView"];
    LWChannel *shownChannel = content.channel;
    NSImageView *coverart = (NSImageView *)[content valueForKey:@"coverart"];
    fprintf(stdout, "LWSHOT-INFO player status %ld wanted %s shown %s cover %d listeners %ld\n",
            (long)LWPlayer.sharedInstance.status,
            live.name.UTF8String,
            shownChannel.name.UTF8String ?: "none",
            coverart.image != nil,
            (long)shownChannel.listenerCount);
    fflush(stdout);

    LWShowThenAnnounce(self.window, [prefix stringByAppendingString:@"-player"]);
}

// What the greyscale setting does shows only whilst the window is not the one in use, so a second
// window takes the focus and sits in a corner rather than over the picture.
- (void)shotInactiveWindow:(NSString *)prefix {
    if (!NSUserDefaults.standardUserDefaults.desaturatesWhenWindowIsInactive) {
        return;
    }

    let corner = NSScreen.mainScreen.visibleFrame;
    let helper = [[NSWindow alloc] initWithContentRect:NSMakeRect(NSMinX(corner) + 4, NSMinY(corner) + 4, 60, 40)
                                             styleMask:NSWindowStyleMaskTitled
                                               backing:NSBackingStoreBuffered
                                                 defer:NO];
    [helper makeKeyAndOrderFront:nil];
    LWSpin(2.0);

    // Lifted but never made key, because being out of use is the whole point of this picture.
    [self.window orderFrontRegardless];
    LWSpin(1.0);
    LWAnnounceShot([prefix stringByAppendingString:@"-greyscale"], self.window.windowNumber);

    [helper close];
    [self.window makeKeyAndOrderFront:nil];
    LWSpin(1.0);
}

- (void)shotPanel:(NSString *)prefix {
    if (!self.statusItemController) {
        return;
    }

    [self.statusItemController performSelector:@selector(toggleThePanel:) withObject:nil];
    LWSpin(2.5);

    for (NSWindow *window in NSApp.windows) {
        if ([window.className containsString:@"StatusMenuPanel"] && window.isVisible) {
            LWShowThenAnnounce(window, [prefix stringByAppendingString:@"-panel"]);
        }
    }

    [self.statusItemController performSelector:@selector(toggleThePanel:) withObject:nil];
    LWSpin(1.0);
}

- (void)shotSettings:(NSString *)prefix {
    [self populatePreferencesWindow:nil];
    LWSpin(3.0);

    for (NSWindow *window in NSApp.windows) {
        if ([window.className containsString:@"Preferences"]) {
            LWShowThenAnnounce(window, [prefix stringByAppendingString:@"-settings"]);
            return;
        }
    }
}
#endif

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
    NSUserDefaults.standardUserDefaults.mainWindowWasOpen = self.window.isVisible;

    [LWUserManager.sharedManager stopListening];
    [LWChannelManager.sharedManager stopListening];

    let isAnonymousUser = [PFAnonymousUtils isLinkedWithUser:PFUser.currentUser];
    if (isAnonymousUser) {
        // if the user isn't logged in (anonymous) we have to keep the
        // last selected filter criteria in user defaults set to LWGridViewFilterCriteriaAvailable
        LWChannelManager.sharedManager.channelFilterCriteria = LWChannelFilterCriteriaAvailable;
    }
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
    [self populateMainWindow];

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
    if (!flag){
        [[self window] makeKeyAndOrderFront:self];
    }

    [NSApp activateIgnoringOtherApps:YES];
    [self populateMainWindow];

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

    [self populateMainWindow];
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
        if (self.window.isVisible) {
            [NSApp activate];
            [self.window makeKeyAndOrderFront:self];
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

// Only the Mac remembers the toolbar selection and preloads covers at the grid's display size.
- (void)setupCatalog {
    let manager = LWChannelManager.sharedManager;
    manager.channelFilterCriteria = NSUserDefaults.standardUserDefaults.channelFilterCriteria;
    let center = NSNotificationCenter.defaultCenter;
    [center addObserverForName:LWDidChangeChannelFilterCriteriaNotification object:nil queue:nil usingBlock:^(NSNotification *note) {
        NSUserDefaults.standardUserDefaults.channelFilterCriteria = manager.channelFilterCriteria;
    }];
    [center addObserverForName:LWCatalogDidFinishLoadingNotification object:manager queue:nil usingBlock:^(NSNotification *note) {
        if (manager.lastError) return;
        for (LWChannel *channel in manager.liveChannels) {
            [NSImage cacheCoverOfChannelInBackground:channel drawnAt:kGridItemWidth];
        }
    }];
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

// MARK: - Custom Accessors

- (LWPlayerViewController *)playerViewController {
    return [self.appViewController valueForKeyPath:@"playerViewController"];
}

// MARK: - IBOutlets

// The settings belong to the application rather than to its window, which is what lets them be opened
// from the menu bar whilst no window is standing. Reached through the window, they could not be opened
// before it had been built at least once.
- (void)populatePreferencesWindow:(id)sender {
    if (self.shelfCommands) {
        [self.shelfCommands openSettings];
        return;
    }
    [self.preferences showPreferencesWindow];
}

- (LWPreferencesWindowController *)preferences {
    static dispatch_once_t onceToken;
    static LWPreferencesWindowController *preferences = nil;

    // LWPreferencesSync is left out because nothing is behind its buttons yet, and a pane that does
    // nothing is worse than one that is not offered.
    dispatch_once(&onceToken, ^{
        preferences = LWPreferencesWindowController.new;

        [preferences setPreferencesViewControllers:@[
            LWPreferencesGeneral.new,
            LWPreferencesAppearance.new,
            LWPreferencesAudio.new
        ]];
    });

    return preferences;
}

/**
 Builds the window of the chosen interface. This is the only place that knows about both.

 The shelf replaces the grid only on request, by the launch argument `-LWShelfInterface YES` or a user default of
 that name.

 @return The shelf window, not yet on screen, or the window with the grid, still transparent.
 */
- (NSWindow *)newMainWindow {
    let defaults = NSUserDefaults.standardUserDefaults;
    if ([defaults boolForKey:kShelfInterfaceKey]) {
        let source = [[LWShelfCatalog alloc] initWithCatalog:LWChannelManager.sharedManager users:LWUserManager.sharedManager
                                                      player:LWPlayer.sharedInstance defaults:defaults];
        [source watchConnection];
        let shelf = [[LWShelfView alloc] initWithSource:source];
        [LWShelfPages fillShelf:shelf source:source];
        let settings = [[LWShelfSettings alloc] initWithDefaults:defaults system:LWSettingsSystem.new users:LWUserManager.sharedManager];
        [shelf setContentProvider:^{ return [settings makeView]; } forPage:LWShelfPageSettings];
        shelf.willSignIn = ^{ [settings chooseAccount]; };
        let window = [[LWShelfWindow alloc] initWithShelf:shelf autosaveName:kShelfWindowName];
        let commands = [[LWShelfCommands alloc] initWithWindow:window source:source];
        commands.player = [LWShelfPlayerView addToWindow:window player:LWPlayer.sharedInstance defaults:defaults];
        [commands takeMenu:NSApp.mainMenu];
        self.shelfCommands = commands;
        return window;
    }

    if (!self.appViewController) {
        self.appViewController = LWApplicationViewController.viewController;
    }
    return [NSWindow mainWindowWithContentViewController:self.appViewController];
}

- (void)populateMainWindow {
    if (self.window) {
        if (self.window.isVisible) {
            return;
        }

        if (!self.window.isKeyWindow) {
            [self.window makeKeyAndOrderFront:self];
            return;
        }
    }

    self.window = [self newMainWindow];
    if ([self.window isKindOfClass:LWShelfWindow.class]) {
        [LWChannelManager.sharedManager refreshWithCompletion:nil];
        [self.window makeKeyAndOrderFront:self];
        return;
    }

    @weakify(self);
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.42;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

        @strongify(self);
        self.window.animator.alphaValue = 1.0;

    } completionHandler:nil];
}

@end
