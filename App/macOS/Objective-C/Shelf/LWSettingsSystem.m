//
//  LWSettingsSystem.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import ServiceManagement;
@import UniformTypeIdentifiers;
@import UserNotifications;

#import "LWSettingsSystem.h"
#import "LWAppLanguage.h"
#import "LWPlayer.h"
#import "Macros.h"

@implementation LWSettingsSystem

- (LWApplicationAppearance)appearance { return NSAppearance.applicationAppearance; }
- (void)setAppearance:(LWApplicationAppearance)appearance { NSAppearance.applicationAppearance = appearance; }

- (BOOL)startsAtLogin { return SMAppService.mainAppService.status == SMAppServiceStatusEnabled; }

- (void)setStartsAtLogin:(BOOL)startsAtLogin {
    let service = SMAppService.mainAppService;
    NSError *error = nil;
    let isDone = startsAtLogin ? [service registerAndReturnError:&error] : [service unregisterAndReturnError:&error];
    if (!isDone) LWLogError(@"could not change the login item: %@", error.localizedDescription);
}

- (NSArray<NSString *> *)languages {
    // Base is the development region under the name Xcode gives it, and it is not a language.
    return [[NSBundle.mainBundle.localizations filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"SELF != 'Base'"]]
        sortedArrayUsingSelector:@selector(compare:)];
}

- (void)speakLanguages:(NSArray<NSString *> *)languages { [LWAppLanguage useLanguages:languages inBundle:NSBundle.mainBundle]; }

- (void)applyRemembersSpeakerVolume:(BOOL)remembers { [LWPlayer.sharedInstance setRemembersAirPlaySpeakerVolume:remembers]; }

- (LWNotificationSound *)soundForScope:(LWLiveAnnouncementScope)scope { return [LWNotificationSound selectedSoundForScope:scope]; }
- (void)setSound:(LWNotificationSound *)sound forScope:(LWLiveAnnouncementScope)scope { [LWNotificationSound setSelectedSound:sound forScope:scope]; }
- (void)playSound:(LWNotificationSound *)sound { [sound play]; }

- (void)askWhetherNotificationsAreBlocked:(void (^)(BOOL))answer {
    [UNUserNotificationCenter.currentNotificationCenter getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *settings) {
        let isBlocked = settings.authorizationStatus == UNAuthorizationStatusDenied;
        dispatch_async(dispatch_get_main_queue(), ^{ answer(isBlocked); });
    }];
}

- (void)chooseSubscriptionsIn:(NSWindow *)window completion:(void (^)(NSURL *))completion {
    let panel = NSOpenPanel.openPanel;
    panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"opml"], UTTypeXML];
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse answer) { completion(answer == NSModalResponseOK ? panel.URL : nil); }];
}

- (void)saveSubscriptions:(NSData *)data in:(NSWindow *)window completion:(void (^)(NSError *))completion {
    let panel = NSSavePanel.savePanel;
    panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"opml"]];
    panel.nameFieldStringValue = @"Playable.opml";
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse answer) {
        NSError *error = nil;
        if (answer == NSModalResponseOK) [data writeToURL:panel.URL options:NSDataWritingAtomic error:&error];
        completion(error);
    }];
}

- (void)openNotificationSettings {
    let address = [@"x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" stringByAppendingString:NSBundle.mainBundle.bundleIdentifier];
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:address]];
}

@end
