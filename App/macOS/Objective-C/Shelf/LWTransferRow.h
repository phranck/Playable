//
//  LWTransferRow.h
//  The setting that takes subscriptions along.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsRow.h"
#import "LWSettingsSystem.h"
#import "LWSubscriptionTransfer.h"

NS_ASSUME_NONNULL_BEGIN

/// Imports and exports all subscriptions, shows how far an import is, and tells in a sentence what it has brought.
@interface LWTransferRow : LWSettingsRow

/**
 A row that shows the import that is on its way, or what the last one has brought.

 @param transfer Carries everything out.
 @param system   Lets the listener choose a file.
 @return The row without a size.
 */
- (instancetype)initWithTransfer:(LWSubscriptionTransfer *)transfer system:(LWSettingsSystem *)system NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithTitle:(NSString *)title note:(nullable NSString *)note accessory:(nullable NSView *)accessory control:(nullable NSView *)control NS_UNAVAILABLE;

/// Called when the row needs another height.
@property (nonatomic, copy, nullable) dispatch_block_t didResize;

/// Lets the listener choose a file to import. Does nothing during an import.
- (void)chooseFile;

@end

NS_ASSUME_NONNULL_END
