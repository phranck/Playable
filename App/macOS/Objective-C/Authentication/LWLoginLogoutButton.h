//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//
//  http://en.gravatar.com/site/implement/images/

#import "NSButton+Tools.h"
#import "LWToolbarActionButton.h"

NS_ASSUME_NONNULL_BEGIN

@interface LWLoginLogoutButton : LWToolbarActionButton

/// @param image A photograph, or nil for a button that is to show a symbol instead.
+ (instancetype)buttonWithImage:(nullable NSImage *)image actionHandler:(LWButtonActionhandler)actionHandler;

/**
 The symbol standing in for somebody who has no picture of their own, by name.

 Kept apart from -image, which is for a photograph. AppKit tints a template symbol for the button's
 state, whilst a photograph keeps its own colors and is clipped to a circle.
 */
@property (nonatomic, copy, nullable) NSString *symbolName;
+ (instancetype)buttonWithTitle:(NSString *)title image:(NSImage *)image actionHandler:(LWButtonActionhandler)actionHandler NS_UNAVAILABLE;
+ (instancetype)buttonWithTitle:(NSString *)title actionHandler:(LWButtonActionhandler)actionHandler NS_UNAVAILABLE;
+ (instancetype)checkboxWithTitle:(NSString *)title actionHandler:(LWButtonActionhandler)actionHandler NS_UNAVAILABLE;
+ (instancetype)radioButtonWithTitle:(NSString *)title actionHandler:(LWButtonActionhandler)actionHandler NS_UNAVAILABLE;


@end

NS_ASSUME_NONNULL_END
