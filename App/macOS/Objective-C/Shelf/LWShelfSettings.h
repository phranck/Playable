//
//  LWShelfSettings.h
//  The settings of the app as sections.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsSystem.h"
#import "LWSettingsView.h"
#import "LWShelfSorting.h"
#import "LWSubscriptionTransfer.h"
#import "LWUserManager.h"

NS_ASSUME_NONNULL_BEGIN

/// Knows every section of the settings with its choices, and what each of them changes.
@interface LWShelfSettings : NSObject

/**
 The settings of the app.

 @param defaults Keeps what is chosen, under the keys the app always used.
 @param system   Everything that is not kept there.
 @param users    Signs in and out.
 @return The settings, which open with the first section.
 */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults system:(LWSettingsSystem *)system users:(LWUserManager *)users NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/**
 Creates the content of the settings sheet.

 @return The sections, with the one open that was open last.
 */
- (LWSettingsView *)makeView;

/// Takes subscriptions along. Without it, as at first, the account does not offer that.
@property (nonatomic, strong, nullable) LWSubscriptionTransfer *transfer;

/// In which order the books stand. Without it, as at first, the appearance does not offer a choice.
@property (nonatomic, strong, nullable) LWShelfSorting *sorting;

/// Lets the next view open with the account.
- (void)chooseAccount;

/// Lets the next view open with the account and ask for a file with subscriptions right away.
- (void)chooseImport;

/// Opens the section about Playable, now where the settings are open and otherwise in the next view.
- (void)chooseAbout;

@end

NS_ASSUME_NONNULL_END
