//
//  LWChoiceControl.h
//  Several words, one of which is chosen.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// How far the area of an underlined word reaches over its letters, in points.
FOUNDATION_EXPORT const CGFloat LWChoiceReach;

/**
 Lets somebody choose exactly one of a few words.

 The pills stand side by side and wrap where the width ends. The tabulator key reaches each of them, the arrow keys go
 from one to the next, and space and return choose. To VoiceOver it is a group of radio buttons.
 */
@interface LWChoiceControl : NSView

/**
 A choice in the natural size of a single row.

 @param name    What is chosen, for VoiceOver.
 @param options The words from left to right.
 @return The control with nothing chosen.
 */
- (instancetype)initWithName:(NSString *)name options:(NSArray<NSString *> *)options NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/**
 Whether the words stand there like text and the chosen one has a line below it, instead of lying on pills. `NO` by default.

 Every word then reacts `LWChoiceReach` further on both sides, so the control begins that much before the first letter.
 */
@property (nonatomic, getter=isUnderlined) BOOL underlined;

/// A sign for each word, which an underlined choice shows instead. The words remain for VoiceOver and below the resting pointer.
@property (nonatomic, copy, nullable) NSArray<NSImage *> *icons;

/// A small picture above each word that shows what it chooses, all of one size. Word and picture then share a card instead of a pill.
@property (nonatomic, copy, nullable) NSArray<NSImage *> *pictures;

/// What choosing each word does, told below the resting pointer. A sign without one tells its word.
@property (nonatomic, copy, nullable) NSArray<NSString *> *hints;

/// The index of the chosen word, or `NSNotFound`. Setting it calls nothing.
@property (nonatomic) NSInteger chosenIndex;

/// Called after somebody pressed a word, also the one that is chosen already.
@property (nonatomic, copy, nullable) void (^choose)(NSInteger index);

/// Whether something can be chosen. `YES` by default.
@property (nonatomic, getter=isEnabled) BOOL enabled;

/**
 The height all rows need.

 @param width The width in points.
 @return The height in points.
 */
- (CGFloat)heightForWidth:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
