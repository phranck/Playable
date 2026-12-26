//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/**
 What stands where there is nothing to show.

 A symbol above a title above a sentence saying what would be there, the lot centred and drawn in the
 colours a quiet notice takes. Built the way SwiftUI's ContentUnavailableView is, because a place with
 nothing in it still has to say which place it is.

 It knows nothing of what it is standing in for: the symbol, the title and the sentence are handed in.
 */
@interface LWContentUnavailableView : NSView

/**
 The full size, for a window.

 @param symbolName The SF Symbol shown above the title.
 @param title      What is missing, in a few words, already localized.
 @param message    A sentence saying what would be here, already localized. May be nil.
 @return The view, ready to be laid out over whatever is empty.
 */
+ (instancetype)viewWithSymbolNamed:(NSString *)symbolName
                              title:(NSString *)title
                            message:(nullable NSString *)message;

/**
 The full size in fonts of the caller, for a place whose other texts are not set in the font of the app.

 @param symbolName  The SF Symbol shown above the title.
 @param title       What is missing, in a few words, already localized.
 @param message     A sentence saying what would be here, already localized. May be nil.
 @param titleFont   The font of the title.
 @param messageFont The font of the sentence.
 @return The view, ready to be laid out over whatever is empty.
 */
+ (instancetype)viewWithSymbolNamed:(NSString *)symbolName
                              title:(NSString *)title
                            message:(nullable NSString *)message
                          titleFont:(NSFont *)titleFont
                        messageFont:(NSFont *)messageFont;

/**
 The same thing small enough for a card in the menu bar panel.

 @param symbolName The SF Symbol shown above the title.
 @param title      What is missing, in a few words, already localized.
 @param message    A sentence saying what would be here, already localized. May be nil.
 @return The view, ready to go into a card.
 */
+ (instancetype)compactViewWithSymbolNamed:(NSString *)symbolName
                                     title:(NSString *)title
                                   message:(nullable NSString *)message;

@end

NS_ASSUME_NONNULL_END
