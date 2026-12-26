//
//  LWDotMatrix.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWDotMatrix.h"

/// One character's pattern.
typedef struct {
    unichar unit;
    uint8_t rows[LWGlyphRows];
} LWGlyph;

static const LWGlyph LWGlyphs[] = {
#include "LWDotGlyphs.h"
};

/// The pattern of a UTF-16 unit, or NULL.
static const uint8_t *LWFindGlyph(unichar unit) {
    size_t low = 0, high = sizeof LWGlyphs / sizeof *LWGlyphs;
    while (low < high) {
        size_t middle = (low + high) / 2;
        if (LWGlyphs[middle].unit == unit) return LWGlyphs[middle].rows;
        if (LWGlyphs[middle].unit < unit) low = middle + 1; else high = middle;
    }
    return NULL;
}

/// The pattern of one character: itself, without its marks, as a capital, then the question mark. Whitespace has none.
static const uint8_t *LWPattern(NSString *character) {
    if ([character stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].length == 0) return NULL;
    for (NSString *form in @[character, character.uppercaseString]) {
        for (NSString *candidate in @[form.precomposedStringWithCanonicalMapping, form.decomposedStringWithCanonicalMapping]) {
            const uint8_t *rows = LWFindGlyph([candidate characterAtIndex:0]);
            if (rows) return rows;
        }
    }
    return LWFindGlyph('?');
}

/// The colors of the tones, 0xRRGGBB, for each phosphor: ghost, normal, bright.
static const uint32_t LWShades[3][3] = {
    {0x1B3438, 0x5FB7C7, 0x7AEBFF},
    {0x2A2E38, 0xCDD6E6, 0xF4F8FF},
    {0x3A2A0E, 0xE0A53A, 0xFFCF6B},
};

/// The color of a tone. Dim lies three quarters from ghost to normal, peak three fifths from bright to white.
static uint32_t LWShade(LWPhosphor phosphor, LWTone tone) {
    const uint32_t *shades = LWShades[phosphor];
    uint32_t from = shades[0], to = shades[1];
    double share = tone == LWToneDim ? 0.75 : 0.6;
    switch (tone) {
        case LWToneGhost: return shades[0];
        case LWToneNormal: return shades[1];
        case LWToneBright: return shades[2];
        case LWToneDim: break;
        case LWTonePeak: from = shades[2]; to = 0xFFFFFF; break;
    }
    uint32_t mixed = 0;
    for (int shift = 0; shift < 24; shift += 8) {
        mixed |= (uint32_t)lround(((from >> shift) & 0xFF) * (1 - share) + ((to >> shift) & 0xFF) * share) << shift;
    }
    return mixed;
}

/// The measures of a seven segment digit in dots.
typedef struct { NSInteger stroke, width, height, gap; } LWDigitForm;

static const LWDigitForm LWNumberForm = {2, 8, 14, 3};

/// The segments a character lights: bit 0 the upper one, then clockwise, bit 6 the middle one.
static uint8_t LWSegments(unichar character) {
    static const uint8_t digits[] = {0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F};
    if (character == '-') return 0x40;
    return character >= '0' && character <= '9' ? digits[character - '0'] : 0;
}

/// The font of a name, and the row its letters stand on. Its outlines become dots without smoothing.
static const CGFloat LWNameSize = 16;
enum { LWNameRows = 20, LWNameBase = 15 };

static CTLineRef LWCreateNameLine(NSString *text) {
    NSDictionary *style = @{NSFontAttributeName: LWNameFont(LWNameSize), (id)kCTForegroundColorFromContextAttributeName: @YES};
    return CTLineCreateWithAttributedString((CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:style]);
}

@implementation LWDotPicture {
    NSMutableData *_pixels;
    LWPhosphor _phosphor;
}

- (instancetype)initWithColumns:(NSInteger)columns rows:(NSInteger)rows phosphor:(LWPhosphor)phosphor {
    if ((self = [super init])) {
        _columns = MAX(columns, 1);
        _rows = MAX(rows, 1);
        _phosphor = phosphor;
        _pixels = [NSMutableData dataWithLength:(NSUInteger)(_columns * _rows * 4)];
    }
    return self;
}

- (void)lightColumn:(NSInteger)column row:(NSInteger)row width:(NSInteger)width height:(NSInteger)height tone:(LWTone)tone strength:(CGFloat)strength {
    uint32_t shade = LWShade(_phosphor, tone), ghost = LWShade(_phosphor, LWToneGhost), pixel = 0xFF000000;
    for (int shift = 0; shift < 24; shift += 8) {
        pixel |= (uint32_t)lround(((ghost >> shift) & 0xFF) * (1 - strength) + ((shade >> shift) & 0xFF) * strength) << shift;
    }
    uint32_t *pixels = _pixels.mutableBytes;
    for (NSInteger y = MAX(row, 0); y < MIN(row + height, _rows); y++) {
        for (NSInteger x = MAX(column, 0); x < MIN(column + width, _columns); x++) {
            pixels[y * _columns + x] = pixel;
        }
    }
}

- (void)write:(NSString *)text column:(NSInteger)column row:(NSInteger)row size:(NSInteger)size tone:(LWTone)tone {
    __block NSInteger cell = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        (void)range; (void)enclosing; (void)stop;
        const uint8_t *rows = LWPattern(character);
        // The patterns of these four begin at the height of a small letter and reach below the line.
        NSInteger drop = [@"gpqy" containsString:character] ? LWLineRows - LWGlyphRows : 0;
        for (int y = 0; rows && y < LWGlyphRows; y++) {
            for (int x = 0; x < 5; x++) {
                if (rows[y] & (1 << (4 - x))) {
                    [self lightColumn:column + (cell * LWCellColumns + x) * size row:row + (y + drop) * size width:size height:size tone:tone strength:1];
                }
            }
        }
        cell++;
    }];
}

- (void)write:(NSString *)text column:(NSInteger)column row:(NSInteger)row face:(LWFace)face tone:(LWTone)tone {
    switch (face) {
        case LWFaceSmall: [self write:text column:column row:row size:1 tone:tone]; break;
        case LWFaceName: [self writeName:text column:column row:row tone:tone]; break;
        case LWFaceNumber: [self writeNumber:text column:column row:row form:LWNumberForm tone:tone]; break;
    }
}

- (void)writeName:(NSString *)text column:(NSInteger)column row:(NSInteger)row tone:(LWTone)tone {
    NSInteger width = [LWDotPicture columnsOfText:text face:LWFaceName];
    if (width < 1) return;
    NSMutableData *ink = [NSMutableData dataWithLength:(NSUInteger)(width * LWNameRows)];
    CGContextRef context = CGBitmapContextCreate(ink.mutableBytes, (size_t)width, LWNameRows, 8, (size_t)width, NULL, (CGBitmapInfo)kCGImageAlphaOnly);
    CGContextSetShouldAntialias(context, false);
    CGContextSetTextPosition(context, 0, LWNameRows - LWNameBase);
    CTLineRef line = LWCreateNameLine(text);
    CTLineDraw(line, context);
    CFRelease(line);
    CGContextRelease(context);
    const uint8_t *dots = ink.bytes;
    for (NSInteger y = 0; y < LWNameRows; y++) for (NSInteger x = 0; x < width; x++) {
        if (dots[y * width + x] > 127) [self lightColumn:column + x row:row + y width:1 height:1 tone:tone strength:1];
    }
}

/// The ends of the segments are cut at an angle, and one dark dot parts them from each other.
- (void)writeNumber:(NSString *)text column:(NSInteger)column row:(NSInteger)row form:(LWDigitForm)form tone:(LWTone)tone {
    NSInteger middle = (form.height - form.stroke) / 2, half = (form.stroke - 1) / 2;
    for (NSUInteger index = 0; index < text.length; index++) {
        unichar character = [text characterAtIndex:index];
        if (character == ':') {
            for (int dot = 0; dot < 2; dot++) [self lightColumn:column row:row + (dot ? form.height - middle / 2 - form.stroke : middle / 2) width:form.stroke height:form.stroke tone:tone strength:1];
            column += form.stroke + form.gap;
            continue;
        }
        uint8_t lit = LWSegments(character);
        void (^light)(int, NSInteger, NSInteger, NSInteger, NSInteger) = ^(int segment, NSInteger x, NSInteger y, NSInteger width, NSInteger height) {
            if (lit & (1 << segment)) [self lightColumn:column + x row:row + y width:width height:height tone:tone strength:1];
        };
        for (NSInteger depth = 0; depth < form.stroke; depth++) {
            NSInteger across = form.width - 2 * (1 + depth), upper = middle + half - 1 - 2 * depth, right = form.width - 1 - depth, lower = form.height - middle - half + depth;
            NSInteger inset = 2 + labs(2 * depth - form.stroke + 1) / 2;
            light(0, 1 + depth, depth, across, 1);
            light(3, 1 + depth, form.height - 1 - depth, across, 1);
            light(6, inset, middle + depth, form.width - 2 * inset, 1);
            light(5, depth, 1 + depth, 1, upper);
            light(1, right, 1 + depth, 1, upper);
            light(4, depth, lower, 1, upper);
            light(2, right, lower, 1, upper);
        }
        column += form.width + form.gap;
    }
}

- (void)writeRows:(const uint8_t *)rows column:(NSInteger)column row:(NSInteger)row size:(NSInteger)size tone:(LWTone)tone {
    for (int y = 0; y < LWGlyphRows; y++) for (int x = 0; x < 5; x++) {
        if (rows[y] & (1 << (4 - x))) [self lightColumn:column + x * size row:row + y * size width:size height:size tone:tone strength:1];
    }
}

- (LWDotPicture *)turned {
    LWDotPicture *turned = [[LWDotPicture alloc] initWithColumns:_rows rows:_columns phosphor:_phosphor];
    const uint32_t *from = _pixels.bytes;
    uint32_t *to = turned->_pixels.mutableBytes;
    for (NSInteger y = 0; y < _rows; y++) for (NSInteger x = 0; x < _columns; x++) to[x * _rows + _rows - 1 - y] = from[y * _columns + x];
    return turned;
}

- (id)image {
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)_pixels.copy);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate((size_t)_columns, (size_t)_rows, 8, 32, (size_t)_columns * 4, space,
                                     (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return CFBridgingRelease(image);
}

+ (NSInteger)columnsOfText:(NSString *)text size:(NSInteger)size {
    __block NSInteger cells = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        (void)character; (void)range; (void)enclosing; (void)stop;
        cells++;
    }];
    return MAX(cells * LWCellColumns - 1, 0) * size;
}

+ (NSInteger)columnsOfText:(NSString *)text face:(LWFace)face {
    if (face == LWFaceSmall) return [self columnsOfText:text size:1];
    if (face == LWFaceName) {
        CTLineRef line = LWCreateNameLine(text);
        double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
        CFRelease(line);
        return (NSInteger)ceil(width);
    }
    LWDigitForm form = LWNumberForm;
    NSInteger colons = (NSInteger)[text componentsSeparatedByString:@":"].count - 1, digits = (NSInteger)text.length - colons;
    return MAX(digits * (form.width + form.gap) + colons * (form.stroke + form.gap) - form.gap, 0);
}

+ (NSInteger)rowsOfFace:(LWFace)face {
    if (face == LWFaceSmall) return LWLineRows;
    return face == LWFaceName ? LWNameRows : LWNumberForm.height;
}

@end

/// What shows in the gaps between the dots: the glass of a display over its dark frame.
static const uint32_t LWGapShade = 0x06090B;

@implementation LWDotField

+ (CGSize)sizeWithColumns:(NSInteger)columns rows:(NSInteger)rows {
    CGFloat gap = LWDotPitch - LWDotSize;
    return CGSizeMake(columns * LWDotPitch - gap, rows * LWDotPitch - gap);
}

+ (NSColor *)restColor:(LWPhosphor)phosphor {
    // A dot covers 1.5 of 2 points each way.
    return [LWHex(LWGapShade, 1) blendedColorWithFraction:0.5625 ofColor:LWHex(LWShade(phosphor, LWToneGhost), 1)];
}

+ (instancetype)fieldWithColumns:(NSInteger)columns rows:(NSInteger)rows {
    LWDotField *field = [self layer];
    CGSize size = [self sizeWithColumns:columns rows:rows];
    field.bounds = CGRectMake(0, 0, size.width, size.height);
    field.anchorPoint = CGPointZero;
    field.masksToBounds = YES;
    CALayer *dots = [CALayer layer];
    dots.anchorPoint = CGPointZero;
    dots.bounds = CGRectMake(0, 0, columns, rows);
    dots.transform = CATransform3DMakeScale(LWDotPitch, LWDotPitch, 1);
    field->_dots = dots;
    [field addSublayer:dots];
    CALayer *lattice = LWLayer(field.bounds);
    LWDrawLayer(lattice, ^(CGContextRef context) {
        CGContextSetFillColorWithColor(context, LWHex(LWGapShade, 1).CGColor);
        for (NSInteger column = 0; column < columns; column++) CGContextFillRect(context, CGRectMake(column * LWDotPitch + LWDotSize, 0, LWDotPitch - LWDotSize, size.height));
        for (NSInteger row = 0; row < rows; row++) CGContextFillRect(context, CGRectMake(0, row * LWDotPitch + LWDotSize, size.width, LWDotPitch - LWDotSize));
    });
    [field addSublayer:lattice];
    field.phosphor = LWPhosphorBlue;
    return field;
}

- (void)setPhosphor:(LWPhosphor)phosphor {
    _phosphor = phosphor;
    LWWithoutAnimation(^{ self->_dots.backgroundColor = LWHex(LWShade(phosphor, LWToneGhost), 1).CGColor; });
}

+ (CALayer *)pictureLayerAtColumn:(NSInteger)column row:(NSInteger)row columns:(NSInteger)columns rows:(NSInteger)rows {
    CALayer *layer = [CALayer layer];
    layer.anchorPoint = CGPointZero;
    layer.frame = CGRectMake(column, row, columns, rows);
    layer.magnificationFilter = kCAFilterNearest;
    layer.minificationFilter = kCAFilterNearest;
    return layer;
}

@end

/// Fills the glass of a display with its light upper left and dark lower right edge.
static void LWDrawGlass(CGContextRef context, CGPathRef glass) {
    LWFill(context, glass, [NSColor colorWithSRGBRed:5 / 255.0 green:8 / 255.0 blue:10 / 255.0 alpha:0.92]);
    LWInnerShadow(context, glass, LWWhite(0.03), 1, 1, 0);
    LWInnerShadow(context, glass, LWBlack(0.6), -1, -1, 0);
}

void LWDrawDisplayGround(CGContextRef context, CGPathRef hole) {
    LWGradientDown(context, hole, @[LWHex(0x16181A, 1), LWHex(0x0C0D0E, 1)], nil);
    LWInnerShadow(context, hole, LWBlack(0.7), 0, 2, 2.5);
}

void LWDrawDisplayFrame(CGContextRef context, CGRect rect, CGFloat corner) {
    CGPathRef frame = LWRounded(rect, corner);
    LWDrawDisplayGround(context, frame);
    LWInnerShadow(context, frame, LWWhite(0.04), 0, -1, 0);
    LWDrawGlass(context, LWRounded(CGRectInset(rect, 2, 2), MAX(corner - 2, 1)));
}
