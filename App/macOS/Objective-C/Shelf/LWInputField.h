//
//  LWInputField.h
//  One line for typing.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// The height of every input field in points.
FOUNDATION_EXPORT const CGFloat LWInputFieldHeight;

/// What somebody types into a field, which decides what macOS offers to fill in.
typedef NS_ENUM(NSInteger, LWInputKind) {
    LWInputKindUsername,
    LWInputKindEmail,
    /// The password of an account that exists.
    LWInputKindPassword,
    /// The password of a new account.
    LWInputKindNewPassword
};

/// One line for typing with round corners. It shows a blue frame whilst it is written in, and Return finishes.
@interface LWInputField : NSView

/**
 An empty field.

 @param name What belongs into it. It stands in the empty field, and VoiceOver says it.
 @param kind What is typed. A password stays hidden.
 @return The field without a width.
 */
- (instancetype)initWithName:(NSString *)name kind:(LWInputKind)kind NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// What it asks for.
@property (nonatomic, readonly) LWInputKind kind;

/// What stands in it.
@property (nonatomic, copy) NSString *text;

/// Whether it can be written in. `YES` by default.
@property (nonatomic, getter=isEnabled) BOOL enabled;

/// Called for the Return key.
@property (nonatomic, copy, nullable) dispatch_block_t submit;

/// Puts the cursor into it.
- (void)focus;

@end

NS_ASSUME_NONNULL_END
