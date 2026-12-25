//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import UserNotifications;

#import "LWAudioSettingsPreferences.h"

@class LWChannelManager, LWPodcastFavorites, LWUserManager;
@protocol LWNotificationRequesting;

NS_ASSUME_NONNULL_BEGIN

/// Tells whether a start was already announced, and records it for every registration of the podcast.
typedef BOOL (^LWStartRecord)(NSArray<NSString *> *registrations, NSString *state);

/**
 Announces broadcasts while Playable runs on the Mac.

 LiveQuery reports every start, usually before the push from iCloud arrives, so a followed podcast is announced here as
 well. The notification extension finds that start in the shared history and keeps the push silent. Where the push was
 faster, the same history keeps this announcement back. `LWLiveAnnouncementPolicy` decides everything else, as on iPhone.

 The notification itself is the Mac's own: macOS ignores the sound a notification names, so none is named and the
 chosen tone is played beside it. Issue #16 holds those measurements.

 Main thread only.
 */
@interface LWLiveAnnouncer : NSObject

/**
 Starts observing. Nothing is announced before the first loaded catalog, which only tells what is already running.

 @param catalog   Source of the state reports and the names.
 @param users     Owner of the listener.
 @param favorites Followed podcasts.
 @param defaults  Store of the settings, read again for every announcement.
 @param center    Receives the notifications.
 @param record    History shared with the notification extension.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog
                    userManager:(LWUserManager *)users
                      favorites:(LWPodcastFavorites *)favorites
                       defaults:(NSUserDefaults *)defaults
                         center:(id<LWNotificationRequesting>)center
                         record:(LWStartRecord)record;
- (instancetype)init NS_UNAVAILABLE;

/// Plays the tone chosen for followed or for other podcasts. Tests replace it.
@property (nonatomic, copy) void (^playTone)(LWAudioScope scope);

/**
 Decides how a push is shown that arrives while Playable is in front.

 @param content What the notification extension made of the push, or the unchanged push where it did not run.
 @return `LWAudioAnnouncementNone` where the start was already announced or could not be confirmed.
 */
- (LWAudioAnnouncement)announcementForPush:(UNNotificationContent *)content;

@end

NS_ASSUME_NONNULL_END
