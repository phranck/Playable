//
//  LWSettingsText.h
//  The texts of the settings, in words and as labels.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 A text of the settings in the language of the app.

 @param key The English text, as `Settings.xcstrings` lists it.
 @return The text.
 */
FOUNDATION_EXPORT NSString *LWSettingsText(NSString *key);

/**
 A text that wraps where its room ends.

 @param text   The text.
 @param size   The size of its letters in points.
 @param weight Their weight.
 @param color  Their color.
 @return The label without a place.
 */
FOUNDATION_EXPORT NSTextField *LWSettingsLabel(NSString *text, CGFloat size, NSFontWeight weight, NSColor *color);

/**
 Puts a label exactly where its letters begin and gives it the height it needs.

 @param label The label.
 @param left  Where its letters begin.
 @param top   Its upper edge.
 @param width The greatest width of its lines.
 @return Its lower edge.
 */
FOUNDATION_EXPORT CGFloat LWSettingsPlace(NSTextField *label, CGFloat left, CGFloat top, CGFloat width);

NS_ASSUME_NONNULL_END
