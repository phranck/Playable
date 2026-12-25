//
//  LWShelfDevice.h
//  How an output of the sound page looks: its picture, its name and what it is.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Draws a device into the current flipped view, its texts as one block around the middle.

 @param name    The name its owner gave it.
 @param product What it is, in small letters below the name. `nil` leaves the name alone in the middle.
 @param image   A symbol, which takes the color, or a picture, which keeps its own. `nil` moves the texts to the left.
 @param room    The room for all of it. Texts that do not fit end in three dots.
 @param color   The color of the texts and of a symbol.
 */
FOUNDATION_EXPORT void LWShelfDrawDevice(NSString *name, NSString *_Nullable product, NSImage *_Nullable image, NSRect room, NSColor *color);

NS_ASSUME_NONNULL_END
