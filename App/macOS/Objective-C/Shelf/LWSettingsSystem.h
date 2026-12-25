//
//  LWSettingsSystem.h
//  What the settings change outside of the user defaults.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWConstants.h"
#import "LWNotificationSound.h"
#import "NSAppearance+Playable.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Everything the settings change outside of the user defaults they are given.

 Tests replace it, so they change neither the login items nor the sounds nor the appearance of the app.
 */
@interface LWSettingsSystem : NSObject

/// The appearance of the whole app.
@property (nonatomic) LWApplicationAppearance appearance;

/// Whether macOS starts Playable at login. macOS may refuse a change, so read it again after setting it.
@property (nonatomic) BOOL startsAtLogin;

/// The languages Playable speaks, as sorted codes.
@property (nonatomic, readonly) NSArray<NSString *> *languages;

/**
 Lets Playable speak another language from now on.

 @param languages The preferred ones in order, the best first.
 */
- (void)speakLanguages:(NSArray<NSString *> *)languages;

/**
 Lets the player remember the volume of each AirPlay speaker from now on.

 @param remembers Whether it does.
 */
- (void)applyRemembersSpeakerVolume:(BOOL)remembers;

/**
 The sound for podcasts that go live.

 @param scope Which podcasts.
 @return The chosen sound.
 */
- (LWNotificationSound *)soundForScope:(LWLiveAnnouncementScope)scope;

/**
 Chooses the sound for podcasts that go live.

 @param sound The sound.
 @param scope Which podcasts.
 */
- (void)setSound:(LWNotificationSound *)sound forScope:(LWLiveAnnouncementScope)scope;

/**
 Lets somebody hear a sound.

 @param sound The sound.
 */
- (void)playSound:(LWNotificationSound *)sound;

/**
 Asks whether macOS keeps the notifications of Playable back.

 @param answer Called on the main thread.
 */
- (void)askWhetherNotificationsAreBlocked:(void (^)(BOOL isBlocked))answer;

/**
 Lets the listener choose a file with subscriptions.

 @param window     The window that asks.
 @param completion Receives the file on the main thread, or `nil` when the listener has changed their mind.
 */
- (void)chooseSubscriptionsIn:(NSWindow *)window completion:(void (^)(NSURL *_Nullable file))completion;

/**
 Lets the listener choose where a file with subscriptions goes, and writes it.

 @param data       The file.
 @param window     The window that asks.
 @param completion Receives on the main thread why it could not be written, or `nil`. Changing one's mind is no error.
 */
- (void)saveSubscriptions:(NSData *)data in:(NSWindow *)window completion:(void (^)(NSError *_Nullable error))completion;

/// Opens the notifications of Playable in System Settings.
- (void)openNotificationSettings;

@end

NS_ASSUME_NONNULL_END
