//
//  LWShelfDevice.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfDevice.h"
#import "LWShelfLettering.h"
#import "Macros.h"

/// The measures of Podlive's list of speakers.
static const CGFloat kSymbolRoom = 30, kSymbolSize = 23, kPictureSide = 44, kSymbolGap = 12;
static const CGFloat kNameSize = 16, kProductSize = 12.5, kProductStrength = 0.75;
/// How far the middle of each line lies from the middle of both.
static const CGFloat kNameRise = 8.5, kProductDrop = 9.5;

static void DrawImage(NSImage *image, NSPoint middle, NSColor *color) {
    var shown = image;
    var size = NSMakeSize(kPictureSide, kPictureSide);
    if (image.isTemplate) {
        let look = [[NSImageSymbolConfiguration configurationWithPointSize:kSymbolSize weight:NSFontWeightRegular]
            configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[color]]];
        shown = [image imageWithSymbolConfiguration:look] ?: image;
        let scale = MIN(1, kSymbolRoom / MAX(shown.size.width, shown.size.height));
        size = NSMakeSize(shown.size.width * scale, shown.size.height * scale);
    }
    [shown drawInRect:NSMakeRect(middle.x - size.width / 2, middle.y - size.height / 2, size.width, size.height)
             fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}

void LWShelfDrawDevice(NSString *name, NSString *product, NSImage *image, NSRect room, NSColor *color) {
    var left = NSMinX(room);
    let middle = NSMidY(room);
    if (image) {
        DrawImage(image, NSMakePoint(left + kSymbolRoom / 2, middle), color);
        left += kSymbolRoom + kSymbolGap;
    }
    let limit = MAX(0, NSMaxX(room) - left);
    let title = [[LWShelfLettering alloc] initWithText:name font:[NSFont systemFontOfSize:kNameSize weight:LWShelfStrongWeight] limit:limit];
    [title drawAtLeft:left middle:middle - (product ? kNameRise : 0) color:color];
    if (!product) return;

    let note = [[LWShelfLettering alloc] initWithText:product font:[NSFont systemFontOfSize:kProductSize] limit:limit];
    [note drawAtLeft:left middle:middle + kProductDrop color:[color colorWithAlphaComponent:kProductStrength]];
}
