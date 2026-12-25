//
//  LWSettingsFlow.h
//  Buttons, input fields and messages in rows.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Buttons, input fields and messages below the name of a setting.

 Buttons stand side by side and wrap where the width ends. A field or a message has a row of its own. What is hidden
 takes no room.
 */
@interface LWSettingsFlow : NSView

/**
 Takes the views in the order in which they stand and in which the keyboard reaches them.

 @param items The views.
 @return The flow without a size.
 */
- (instancetype)initWithItems:(NSArray<NSView *> *)items NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/**
 The height all rows need.

 @param width The width in points.
 @return The height in points.
 */
- (CGFloat)heightForWidth:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
