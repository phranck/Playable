//
//  LWMarkedLabel.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreText/CoreText.h>
#import "LWMarkedLabel.h"
#import "LWShelfPictures.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSTextField+Shelf.h"

/// How many bytes the kept pictures may need, enough for several screens of either view.
static const NSUInteger kMostBytes = 32 << 20;

/// The finished pictures by everything that changes their look.
static NSCache<NSAttributedString *, id> *Pictures(void) {
    static NSCache<NSAttributedString *, id> *pictures;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pictures = NSCache.new;
        pictures.totalCostLimit = kMostBytes;
    });
    return pictures;
}

@implementation LWMarkedLabel {
    /// Knows the text and paints it. It is in no window, because there it would show the text by itself as well.
    NSTextField *_text;
}

+ (instancetype)shelfLabelWithSize:(CGFloat)size weight:(NSFontWeight)weight color:(NSColor *)color {
    let label = [self new];
    label->_text = [NSTextField shelfLabelWithSize:size weight:weight color:color];
    label.layerContentsPlacement = NSViewLayerContentsPlacementTopLeft;
    return label;
}

- (BOOL)isFlipped { return YES; }

- (NSString *)stringValue { return _text.stringValue; }

- (void)setStringValue:(NSString *)text {
    if (!_markedRange.length && [text isEqualToString:_text.stringValue]) return;

    _markedRange = NSMakeRange(0, 0);
    _text.stringValue = text;
    self.needsDisplay = YES;
}

- (void)setMarkedRange:(NSRange)range {
    if (NSEqualRanges(range, _markedRange)) return;

    let text = self.stringValue;
    self.stringValue = text;
    if (!range.length || NSMaxRange(range) > text.length) return;

    _markedRange = range;
    let line = [[NSMutableAttributedString alloc] initWithAttributedString:_text.attributedStringValue];
    [line addAttribute:NSForegroundColorAttributeName value:NSColor.shelfMarkTextColor range:range];
    _text.attributedStringValue = line;
    self.needsDisplay = YES;
}

- (CGFloat)placeAtLeft:(CGFloat)left top:(CGFloat)top width:(CGFloat)width {
    let bottom = [_text placeAtLeft:left top:top width:width];
    self.frame = _text.frame;
    return bottom;
}

- (void)setFrameSize:(NSSize)size {
    if (!NSEqualSizes(size, self.frame.size)) self.needsDisplay = YES;
    [super setFrameSize:size];
}

// MARK: - The picture

- (BOOL)wantsUpdateLayer { return YES; }

- (void)updateLayer {
    // Most lines are much shorter than their room, and a small picture is painted and shown sooner.
    let size = NSMakeSize(MIN(NSWidth(self.bounds), ceil(_text.cell.cellSize.width)), NSHeight(self.bounds));
    let scale = self.window.backingScaleFactor ?: 1;
    let look = [NSString stringWithFormat:@"%@ %@ %g %@", NSStringFromSize(size), NSStringFromRange(_markedRange), scale, NSAppearance.currentDrawingAppearance.name];
    // The color is the one of this moment, because it also follows the contrast.
    let key = [[NSAttributedString alloc] initWithString:self.stringValue attributes:@{
        NSFontAttributeName: _text.font, NSForegroundColorAttributeName: (id)_text.textColor.CGColor, @"look": look
    }];
    id picture = [Pictures() objectForKey:key];
    if (!picture) {
        picture = [LWShelfPictures pictureWithSize:size scale:scale paint:^{ [self paint]; }];
        let image = (__bridge CGImageRef)picture;
        [Pictures() setObject:picture forKey:key cost:CGImageGetBytesPerRow(image) * CGImageGetHeight(image)];
    }
    self.layer.contentsScale = scale;
    self.layer.contents = picture;
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    self.needsDisplay = YES;
}

- (void)paint {
    if (_markedRange.length) {
        id line = CFBridgingRelease(CTLineCreateWithAttributedString((CFAttributedStringRef)_text.attributedStringValue));
        let room = [_text.cell titleRectForBounds:self.bounds];
        // The cell keeps this free beside its letters.
        let left = NSMinX(room) + 2, right = NSMaxX(room) - 2;
        let from = left + CTLineGetOffsetForStringIndex((CTLineRef)line, (CFIndex)_markedRange.location, NULL);
        let to = MIN(right, left + CTLineGetOffsetForStringIndex((CTLineRef)line, (CFIndex)NSMaxRange(_markedRange), NULL));
        let height = ceil(_text.font.ascender - _text.font.descender);
        if (from < to) [NSColor fillShelfMarkFrom:from to:to top:NSMinY(room) height:height];
    }
    [_text.cell drawWithFrame:self.bounds inView:self];
}

@end
