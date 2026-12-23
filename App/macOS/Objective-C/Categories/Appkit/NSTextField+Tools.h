//
//  Created by Frank Gregor on 12/02/15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

/**
 A label that draws in the colour it is given rather than blending into what is behind it.

 AppKit draws a text field inside a visual effect view vibrantly, which mixes it into the material.
 Over something dark that reads as intended; over something light it leaves a pale line, whilst a symbol
 beside it, which is an image view and gets no such treatment, stays perfectly readable. Anywhere the
 two stand together, this is the label to use.

 Built with +playableLabel, like every other label in the app.
 */
@interface LWPlainLabel : NSTextField
@end


@interface NSTextField (Tools)

/**
 A text field that reads as a label: no border, no background, neither editable nor selectable, and
 laid out by constraints.

 Font, colour, alignment and line count stay with the caller, because every place that shows a label
 wants those differently.
 */
+ (nonnull instancetype)playableLabel;

- (void)setStringValue:(NSString *_Nonnull)stringValue animated:(BOOL)animated;

@end
