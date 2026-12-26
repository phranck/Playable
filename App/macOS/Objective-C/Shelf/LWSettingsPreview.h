//
//  LWSettingsPreview.h
//  Small pictures of what a setting changes.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "NSAppearance+Playable.h"
#import "NSUserDefaults+Playable.h"

NS_ASSUME_NONNULL_BEGIN

/// Pictures for the choices of the appearance, all of one size. Each is drawn anew in the appearance and the accent color of the moment.
@interface LWSettingsPreview : NSObject

/**
 A desktop with a window on it.

 @param look The brightness it shows. The automatic one is half light and half dark.
 @return The picture.
 */
+ (NSImage *)pictureOfLook:(LWApplicationAppearance)look;

/**
 A window with covers behind another app.

 @param isGray Whether it gives up its colors.
 @return The picture.
 */
+ (NSImage *)pictureOfBackgroundInGray:(BOOL)isGray;

/**
 The player in the menu bar with the cover that is playing.

 @param mode Where it takes its color from.
 @return The picture.
 */
+ (NSImage *)pictureOfPlayerTint:(LWPlayerTintMode)mode;

@end

NS_ASSUME_NONNULL_END
