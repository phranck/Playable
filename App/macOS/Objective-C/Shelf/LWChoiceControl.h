//
//  LWChoiceControl.h
//  Several pills, one of which is chosen.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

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
