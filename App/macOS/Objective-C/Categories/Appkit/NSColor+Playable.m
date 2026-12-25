//
//  Created by Frank Gregor on 01/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "NSColor+Playable.h"

/// How strong the colour of a control under the pointer is.
static const CGFloat kPlayerHoverAlpha = 0.6;

@implementation NSColor (Playable)

+ (NSColor *)playerForegroundColor {
    return NSColor.controlTextColor;
}

+ (NSColor *)playerForegroundHoverColor {
    return [NSColor.controlTextColor colorWithAlphaComponent:kPlayerHoverAlpha];
}

@end
