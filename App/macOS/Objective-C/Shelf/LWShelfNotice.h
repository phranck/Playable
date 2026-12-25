//
//  LWShelfNotice.h
//  A sentence at the lower edge of the shelf.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Tells the listener that something they asked for did not happen.

 It slides in from below, lies above everything, takes no clicks and leaves by itself after a few seconds. VoiceOver says it.
 */
@interface LWShelfNotice : NSView

/**
 Shows a sentence at the lower edge of a view, in the middle.

 @param text           The sentence.
 @param view           The flipped view it lies in.
 @param prefersNoMotion Whether it appears without sliding.
 @return The notice, already in the view.
 */
+ (instancetype)showText:(NSString *)text in:(NSView *)view withoutMotion:(BOOL)prefersNoMotion;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The sentence.
@property (nonatomic, copy, readonly) NSString *text;

/// Takes it away before its time.
- (void)hide;

@end

NS_ASSUME_NONNULL_END
