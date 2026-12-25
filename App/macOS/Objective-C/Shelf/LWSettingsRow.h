//
//  LWSettingsRow.h
//  One setting with its name and its control.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// One setting: its name, an explanation and what changes it.
@interface LWSettingsRow : NSView

/**
 A row whose control stands below the text.

 @param title   The name of the setting.
 @param note    An explanation in one sentence, or `nil`.
 @param control An `LWChoiceControl` or an `LWSettingsFlow`, which wrap in the width of the row, or another view that keeps its size.
 @return The row without a size.
 */
- (instancetype)initWithTitle:(NSString *)title note:(nullable NSString *)note control:(nullable NSView *)control;

/**
 A row whose control stands at the right of the text.

 @param title     The name of the setting.
 @param note      An explanation in one sentence, or `nil`.
 @param accessory A switch or a picture in its own size.
 @param control   What stands below the text as well, or `nil`.
 @return The row without a size.
 */
- (instancetype)initWithTitle:(NSString *)title
                         note:(nullable NSString *)note
                    accessory:(nullable NSView *)accessory
                      control:(nullable NSView *)control NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// Whether a line separates it from the next row.
@property (nonatomic) BOOL hasLine;

/**
 The height it needs.

 @param width The width in points.
 @return The height in points.
 */
- (CGFloat)heightForWidth:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
