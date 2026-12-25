//
//  LWShelfHeading.h
//  The place VoiceOver goes to after something opened.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Lies invisibly over a painted heading. It can hold the keyboard focus, so Escape still reaches the shelf.
@interface LWShelfHeading : NSView

/**
 A heading without a place.

 @param text What it says.
 @return The heading.
 */
- (instancetype)initWithText:(NSString *)text;

@end

NS_ASSUME_NONNULL_END
