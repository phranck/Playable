//
//  LWSettingsPage.h
//  A heading with settings below it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWSettingsRow.h"

NS_ASSUME_NONNULL_BEGIN

/// What stands in an open section.
@protocol LWSettingsContent <NSObject>
/// Where VoiceOver and the keyboard go after the section opened.
@property (nonatomic, readonly) NSView *heading;
@end

/// A heading with settings below it. What does not fit into the height scrolls.
@interface LWSettingsPage : NSView <LWSettingsContent>

/**
 A page of settings.

 @param title The heading.
 @return The page without rows and without a size.
 */
- (instancetype)initWithTitle:(NSString *)title NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The settings from top to bottom. All but the last one get a line below them. A row that stays keeps the focus.
@property (nonatomic, copy) NSArray<LWSettingsRow *> *rows;

/// Called when Playable becomes active again and every row has updated itself, because System Settings may have changed something meanwhile.
@property (nonatomic, copy, nullable) dispatch_block_t refresh;

/// Arranges the rows again after one of them needs another height.
- (void)arrange;

@end

NS_ASSUME_NONNULL_END
