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

static BOOL LWIsBlank(NSString *character) { return [character stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length == 0; }

/// The pattern of one character: itself, then as a capital. Whitespace, other scripts and letters with other marks have none.
static const uint8_t *LWPattern(NSString *character) {
    if (LWIsBlank(character)) return NULL;
    for (NSString *form in @[character, character.uppercaseString]) {
        NSString *whole = form.precomposedStringWithCanonicalMapping;
        const uint8_t *rows = whole.length == 1 ? LWFindGlyph([whole characterAtIndex:0]) : NULL;
        if (rows) return rows;
    }
    return NULL;
}

/// The size at which capitals of the system font are as tall as a pattern.
static const CGFloat LWScriptSize = 10;
/// How far a letter may reach beyond the rows of its line without being made smaller. Only a faint edge gets lost.
static const CGFloat LWScriptExcess = 0.6;

/// Draws a line of text with one byte for each dot, which says how much of the dot is covered. A pictogram becomes a gray picture.
static NSData *LWCoverage(NSInteger columns, NSInteger rows, void (^draw)(CGContextRef context)) {
    NSMutableData *ink = [NSMutableData dataWithLength:(NSUInteger)(columns * rows)];
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef context = CGBitmapContextCreate(ink.mutableBytes, (size_t)columns, (size_t)rows, 8, (size_t)columns, gray, (CGBitmapInfo)kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    CGContextSetGrayFillColor(context, 1, 1);
    CGContextSetShouldSmoothFonts(context, false);
    draw(context);
    CGContextRelease(context);
    return ink;
}

static CTLineRef LWCreateLine(NSString *text, NSFont *font) {
    NSDictionary *style = @{NSFontAttributeName: font, (id)kCTForegroundColorFromContextAttributeName: @YES};
    return CTLineCreateWithAttributedString((CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:style]);
}

/// How many UTF-16 units of a text fit into a width together with an ellipsis. The text is laid out once.
static NSUInteger LWUnitsBeforeEllipsis(NSString *text, NSFont *font, CGFloat width) {
    CTLineRef ellipsis = LWCreateLine(@"…", font);
    width -= CTLineGetTypographicBounds(ellipsis, NULL, NULL, NULL);
    CFRelease(ellipsis);
    if (width <= 0) return 0;
    CTTypesetterRef setter = CTTypesetterCreateWithAttributedString((CFAttributedStringRef)[[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: font}]);
    CFIndex units = CTTypesetterSuggestClusterBreak(setter, 0, width);
    CFRelease(setter);
    return (NSUInteger)units;
}

/// Where a name starts so that its first letter lights the first column. The space a font keeps before that letter, or the part that
/// reaches before its place, would move the name off the line of the text below.
static CGFloat LWNameStart(CTLineRef line) { return -round(CGRectGetMinX(CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds))); }

static double LWWidth(CTLineRef line) { return CTLineGetTypographicBounds(line, NULL, NULL, NULL); }

/// The letters of the scripts that run from right to left.
#define LWFromTheRight @"[\\p{Hebrew}\\p{Arabic}\\p{Syriac}\\p{Thaana}\\p{Nko}]"

static BOOL LWMatches(NSString *text, NSString *pattern) { return [text rangeOfString:pattern options:NSRegularExpressionSearch].location != NSNotFound; }

BOOL LWRunsFromTheRight(NSString *text) { return LWMatches(text, @"^\\P{L}*" LWFromTheRight); }

/// Whether a whole text has to come from the fonts of the system. Only they know the order of words that run in both directions, and
/// Latin letters whose marks no pattern has, as in Vietnamese, would stand out between the others.
static BOOL LWNeedsOnePiece(NSString *text) {
    if (LWMatches(text, LWFromTheRight)) return YES;
    __block BOOL needs = NO;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        (void)range; (void)enclosing;
        needs = *stop = !LWPattern(character) && LWMatches(character.decomposedStringWithCanonicalMapping, @"^\\p{Latin}\\p{M}");
    }];
    return needs;
}

/// A stretch of a text in the small face: characters with a pattern, or a stretch of another script. The latter stays in one piece,
/// because its letters may join or run from right to left.
@interface LWStretch : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic) BOOL foreign;
/// The columns from its first one to that of the next stretch.
@property (nonatomic) NSInteger columns;
/// How much of each dot of its line is covered, for another script.
@property (nonatomic) NSData *coverage;
/// The font of another script, in the size that fits its line.
@property (nonatomic) NSFont *font;
@end

@implementation LWStretch

+ (instancetype)stretchOf:(NSString *)text foreign:(BOOL)foreign {
    LWStretch *stretch = [self new];
    stretch.text = text;
    stretch.foreign = foreign;
    if (foreign) [stretch rasterize]; else stretch.columns = [self countOf:text] * LWCellColumns;
    return stretch;
}

+ (NSInteger)countOf:(NSString *)text {
    __block NSInteger count = 0;
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences | NSStringEnumerationSubstringNotRequired usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        (void)character; (void)range; (void)enclosing; (void)stop;
        count++;
    }];
    return count;
}

/// Letters stand on the line of the patterns. Taller ones go down as far as they fit, and those that never fit become smaller.
- (void)rasterize {
    self.font = [NSFont systemFontOfSize:LWScriptSize weight:NSFontWeightMedium];
    CTLineRef line = LWCreateLine(self.text, self.font);
    CGRect ink = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
    CGFloat scale = CGRectIsEmpty(ink) ? 1 : MIN(1, (LWLineRows + LWScriptExcess) / ink.size.height);
    if (scale < 1) {
        CFRelease(line);
        self.font = [NSFont systemFontOfSize:LWScriptSize * scale weight:NSFontWeightMedium];
        line = LWCreateLine(self.text, self.font);
        ink = CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds);
    }
    CGFloat above = CGRectGetMaxY(ink) - LWScriptExcess, below = -CGRectGetMinY(ink) - LWScriptExcess;
    NSInteger base = MIN(MAX(LWGlyphRows, (NSInteger)ceil(above)), LWLineRows - MAX((NSInteger)ceil(below), 0));
    // Marks of some scripts reach beyond the width of their letters.
    NSInteger left = MAX((NSInteger)ceil(-CGRectGetMinX(ink)), 0), columns = MAX(left + (NSInteger)ceil(MAX(LWWidth(line), CGRectGetMaxX(ink))), 1);
    self.coverage = LWCoverage(columns, LWLineRows, ^(CGContextRef context) {
        CGContextSetTextPosition(context, left, LWLineRows - base);
        CTLineDraw(line, context);
    });
    self.columns = columns + 1;
    CFRelease(line);
}

/// How many UTF-16 units of a text in the small face fit into a number of columns together with an ellipsis.
+ (NSUInteger)unitsOf:(NSString *)text beforeEllipsisWithin:(NSInteger)columns {
    NSUInteger units = 0;
    for (LWStretch *stretch in [self stretchesOf:text]) {
        if (stretch.columns + LWCellColumns - 1 <= columns) {
            columns -= stretch.columns;
            units += stretch.text.length;
            continue;
        }
        if (stretch.foreign) return units + LWUnitsBeforeEllipsis(stretch.text, stretch.font, columns);
        NSInteger cells = (columns + 1) / LWCellColumns - 1;
        for (NSUInteger unit = 0; cells > 0 && unit < stretch.text.length; cells--) {
            NSUInteger length = [stretch.text rangeOfComposedCharacterSequenceAtIndex:unit].length;
            unit += length;
            units += length;
        }
        return units;
    }
    return units;
}

/// Blanks and punctuation between two letters of another script, or after the last one, belong to it.
+ (NSArray<LWStretch *> *)stretchesOf:(NSString *)text {
    if (LWNeedsOnePiece(text)) return @[[self stretchOf:text foreign:YES]];

    NSMutableCharacterSet *neutral = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
    [neutral formUnionWithCharacterSet:NSCharacterSet.punctuationCharacterSet];
    NSMutableArray<LWStretch *> *stretches = [NSMutableArray array];
    NSMutableString *known = [NSMutableString string], *foreign = [NSMutableString string], *between = [NSMutableString string];
    void (^finish)(NSMutableString *, BOOL) = ^(NSMutableString *part, BOOL isForeign) {
        if (part.length) [stretches addObject:[self stretchOf:part foreign:isForeign]];
        part.string = @"";
    };
    [text enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByComposedCharacterSequences usingBlock:^(NSString *character, NSRange range, NSRange enclosing, BOOL *stop) {
        (void)range; (void)enclosing; (void)stop;
        if (!LWPattern(character) && !LWIsBlank(character)) {
            finish(known, NO);
            [foreign appendString:between];
            [foreign appendString:character];
            between.string = @"";
        } else if (foreign.length && [character stringByTrimmingCharactersInSet:neutral].length == 0) {
            [between appendString:character];
        } else {
            finish(foreign, YES);
            [known appendString:between];
            [known appendString:character];
            between.string = @"";
        }
    }];
    [foreign appendString:between];
    finish(foreign, YES);
    finish(known, NO);
    return stretches;
}

@end

/// The colors of the tones, 0xRRGGBB, for each phosphor: ghost, normal, bright.
static const uint32_t LWShades[3][3] = {
    {0x213338, 0x75B5C5, 0x96E8FD},
    {0x2A2E38, 0xCDD6E6, 0xF4F8FF},
    {0x372B12, 0xD7A84C, 0xF7D178},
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
static const CGFloat LWNameSize = 18;
enum { LWNameRows = 20, LWNameBase = 15 };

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
    for (LWStretch *stretch in [LWStretch stretchesOf:text]) {
        if (stretch.foreign) [self lay:stretch.coverage columns:stretch.columns - 1 column:column row:row size:size tone:tone];
        else [self writePatterns:stretch.text column:column row:row size:size tone:tone];
        column += stretch.columns * size;
    }
}

/// Lights every dot as much as it is covered.
- (void)lay:(NSData *)coverage columns:(NSInteger)columns column:(NSInteger)column row:(NSInteger)row size:(NSInteger)size tone:(LWTone)tone {
    const uint8_t *dots = coverage.bytes;
    for (NSInteger place = 0; place < (NSInteger)coverage.length; place++) {
        if (dots[place]) [self lightColumn:column + place % columns * size row:row + place / columns * size width:size height:size tone:tone strength:dots[place] / 255.0];
    }
}

- (void)writePatterns:(NSString *)text column:(NSInteger)column row:(NSInteger)row size:(NSInteger)size tone:(LWTone)tone {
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
    NSFont *face = LWNameFont(LWNameSize);
    NSData *coverage = LWCoverage(width, LWNameRows, ^(CGContextRef context) {
        CTLineRef line = LWCreateLine(text, face);
        CGFloat start = LWNameStart(line);
        for (id part in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
            CTRunRef run = (__bridge CTRunRef)part;
            NSFont *font = ((__bridge NSDictionary *)CTRunGetAttributes(run))[NSFontAttributeName];
            // The face of the names has hard dots. What it lacks comes from the system and needs shades.
            CGContextSetShouldAntialias(context, ![font.familyName isEqualToString:face.familyName]);
            CGContextSetTextPosition(context, start, LWNameRows - LWNameBase);
            CTRunDraw(run, context, CFRangeMake(0, 0));
        }
        CFRelease(line);
    });
    [self lay:coverage columns:width column:column row:row size:1 tone:tone];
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
    NSInteger columns = 0;
    for (LWStretch *stretch in [LWStretch stretchesOf:text]) columns += stretch.columns;
    return MAX(columns - 1, 0) * size;
}

+ (NSInteger)columnsOfText:(NSString *)text face:(LWFace)face {
    if (face == LWFaceSmall) return [self columnsOfText:text size:1];
    if (face == LWFaceName) {
        CTLineRef line = LWCreateLine(text, LWNameFont(LWNameSize));
        // The last letter may reach beyond its place.
        double width = MAX(LWWidth(line), CGRectGetMaxX(CTLineGetBoundsWithOptions(line, kCTLineBoundsUseGlyphPathBounds)) + LWNameStart(line));
        CFRelease(line);
        return (NSInteger)ceil(width);
    }
    LWDigitForm form = LWNumberForm;
    NSInteger colons = (NSInteger)[text componentsSeparatedByString:@":"].count - 1, digits = (NSInteger)text.length - colons;
    return MAX(digits * (form.width + form.gap) + colons * (form.stroke + form.gap) - form.gap, 0);
}

/// One measurement finds the place. Another round is only needed where the rest of the text turns out wider without its end.
+ (NSString *)cutText:(NSString *)text toColumns:(NSInteger)columns face:(LWFace)face {
    if (face == LWFaceNumber) return text;

    NSString *kept = text, *shown = text;
    while (kept.length && [self columnsOfText:shown face:face] > columns) {
        NSUInteger units = face == LWFaceName ? LWUnitsBeforeEllipsis(kept, LWNameFont(LWNameSize), columns) : [LWStretch unitsOf:kept beforeEllipsisWithin:columns];
        kept = [kept substringToIndex:[kept rangeOfComposedCharacterSequenceAtIndex:MIN(units, kept.length - 1)].location];
        shown = [kept stringByAppendingString:@"…"];
    }
    return shown;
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

+ (CGSize)displaySizeWithColumns:(NSInteger)columns rows:(NSInteger)rows {
    return CGSizeMake(columns * LWDotPitch + 2 * LWDotPad, rows * LWDotPitch + 2 * LWDotPad);
}

/// The last gap of a field lies outside of it.
+ (CGRect)areaInDisplay:(CGRect)display {
    CGFloat around = 2 * LWDotPad + LWDotPitch - LWDotSize;
    return CGRectMake(display.origin.x + LWDotPad, display.origin.y + LWDotPad, display.size.width - around, display.size.height - around);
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
