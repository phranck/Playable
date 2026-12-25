//
//  LWAccountPage.h
//  The account in the settings.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsPage.h"
#import "LWTransferRow.h"
#import "LWUserManager.h"

NS_ASSUME_NONNULL_BEGIN

/**
 The account: signing in, creating one, resetting the password, signing out and deleting it.

 Whatever goes wrong is told in a sentence below the fields, and what was typed stays there.
 */
@interface LWAccountPage : LWSettingsPage

/**
 The page for whoever is signed in right now.

 @param users    Carries everything out and knows who is signed in.
 @param transfer The row that takes subscriptions along, which stands at the end of the overview, or `nil`.
 @return The page without a size.
 */
- (instancetype)initWithUsers:(LWUserManager *)users transfer:(nullable LWTransferRow *)transfer NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithTitle:(NSString *)title NS_UNAVAILABLE;

@end

NS_ASSUME_NONNULL_END
