//
//  LWShelfTag.h
//  The small sign with the name of a color stripe.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// White in either appearance. It is painted when it appears and then stands still.
@interface LWShelfTag : CALayer

/**
 Shows a name.

 @param name   The name.
 @param middle The horizontal middle of what it names, in points.
 @param limit  The width it has to stay within, in points.
 @param scale  Pixels per point.
 */
- (void)showName:(NSString *)name at:(CGFloat)middle within:(CGFloat)limit scale:(CGFloat)scale;

/// Fades the sign out.
- (void)hide;

@end

NS_ASSUME_NONNULL_END
