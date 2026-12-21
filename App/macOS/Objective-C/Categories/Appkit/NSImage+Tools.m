//
//  Created by Frank Gregor on 05.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

#import "NSImage+Tools.h"

@implementation NSImage (Tools)

+ (NSImage *_Nullable)imageNamed:(NSString *_Nonnull)imageName sizedTo:(NSSize)size {
    NSImage *image = [[NSImage imageNamed:imageName] copy];
    image.size = size;

    return image;
}

- (NSImage *_Nonnull)imageTintedWithColor:(NSColor *_Nullable)inColor  {
    if (!inColor) return self;

    NSImage *tintedImage = [self copy];
    NSSize iconSize = [tintedImage size];
    NSRect iconRect = {NSZeroPoint, iconSize};

    [tintedImage lockFocus];
    [inColor set];
    NSRectFillUsingOperation(iconRect, NSCompositingOperationSourceAtop);
    [tintedImage unlockFocus];

    return tintedImage;
}

@end
