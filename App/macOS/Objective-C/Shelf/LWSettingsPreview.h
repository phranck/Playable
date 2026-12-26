//
//  LWSettingsPreview.h
//  Small pictures of what a setting changes.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfSorting.h"
#import "NSAppearance+Playable.h"

NS_ASSUME_NONNULL_BEGIN

/// Pictures for the choices of the appearance, all of one size. Each is drawn anew in the appearance of the moment.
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
 Books side by side on the wall of the shelf.

 @param kind What they are sorted by. In the own order one of them is lifted.
 @return The picture.
 */
+ (NSImage *)pictureOfOrder:(LWShelfOrderKind)kind;

@end

NS_ASSUME_NONNULL_END
