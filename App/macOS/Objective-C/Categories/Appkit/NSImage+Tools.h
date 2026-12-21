//
//  Created by Frank Gregor on 05.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//

@interface NSImage (Tools)

/**
 A private copy of the named image, scaled to `size`.

 +imageNamed: hands out one shared instance per asset, so resizing what it returns changes that image
 for every other user of it. Anything that needs its own size goes through here.

 @param imageName The asset name.
 @param size      The size to give the copy.
 @return The copy, or nil when no asset carries that name.
 */
+ (NSImage *_Nullable)imageNamed:(NSString *_Nonnull)imageName sizedTo:(NSSize)size;

- (NSImage *_Nonnull)imageTintedWithColor:(NSColor *_Nullable)inColor;

@end
