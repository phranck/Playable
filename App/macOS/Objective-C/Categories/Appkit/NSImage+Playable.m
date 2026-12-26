//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <sys/sysctl.h>
#import "NSImage+Playable.h"
#import "NSImage+Tools.h"

@implementation NSImage (Playable)

+ (NSImage *)channelPlaceholder {
    return [[NSImage imageNamed:@"channel-placeholder" sizedTo:NSMakeSize(256.0, 256.0)] imageTintedWithColor:NSColor.lightGrayColor];
}

+ (NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName pointSize:(CGFloat)pointSize color:(NSColor *)color description:(NSString *)description {
    let symbol = [NSImage imageWithSystemSymbolName:symbolName accessibilityDescription:description];
    if (!symbol) {
        LWLogError(@"no SF Symbol named '%@' on this system", symbolName);
        return nil;
    }

    let sizeConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:pointSize weight:NSFontWeightRegular];
    let configuration = [sizeConfiguration configurationByApplyingConfiguration:
                         [NSImageSymbolConfiguration configurationWithHierarchicalColor:color]];

    return [symbol imageWithSymbolConfiguration:configuration] ?: symbol;
}

- (NSRect)inkBounds {
    let representation = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                 pixelsWide:(NSInteger)ceil(self.size.width)
                                                                 pixelsHigh:(NSInteger)ceil(self.size.height)
                                                              bitsPerSample:8
                                                            samplesPerPixel:4
                                                                   hasAlpha:YES
                                                                   isPlanar:NO
                                                             colorSpaceName:NSDeviceRGBColorSpace
                                                                bytesPerRow:0
                                                               bitsPerPixel:0];
    if (!representation) {
        return NSMakeRect(0.0, 0.0, self.size.width, self.size.height);
    }

    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:representation];
    [self drawInRect:NSMakeRect(0.0, 0.0, self.size.width, self.size.height)];
    [NSGraphicsContext restoreGraphicsState];

    NSInteger left = representation.pixelsWide, right = -1, top = representation.pixelsHigh, bottom = -1;
    for (NSInteger row = 0; row < representation.pixelsHigh; row++) {
        for (NSInteger column = 0; column < representation.pixelsWide; column++) {
            if ([representation colorAtX:column y:row].alphaComponent <= 0.02) {
                continue;
            }

            if (column < left)  left = column;
            if (column > right) right = column;
            if (row < top)      top = row;
            if (row > bottom)   bottom = row;
        }
    }

    if (right < 0) {
        return NSMakeRect(0.0, 0.0, self.size.width, self.size.height);
    }

    // A bitmap counts its rows from the top and an image its coordinates from the bottom.
    return NSMakeRect(left,
                      representation.pixelsHigh - bottom - 1,
                      right - left + 1,
                      bottom - top + 1);
}

+ (NSString *)currentDeviceModel {
    size_t length = 0;
    if (sysctlbyname("hw.model", NULL, &length, NULL, 0) != 0 || length == 0) return nil;

    char model[length];
    if (sysctlbyname("hw.model", model, &length, NULL, 0) != 0) return nil;
    return @(model);
}

+ (NSImage *)currentDeviceImage {
    let model = self.currentDeviceModel;
    if (!model) return nil;

    // Undeclared model tags otherwise produce a generic document icon.
    let type = [UTType typeWithTag:model tagClass:@"com.apple.device-model-code" conformingToType:nil];
    return type.isDeclared ? [NSWorkspace.sharedWorkspace iconForContentType:type] : nil;
}

@end
