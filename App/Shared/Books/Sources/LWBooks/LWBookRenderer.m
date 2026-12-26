//
//  LWBookRenderer.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import CoreText;

#import "LWBookRenderer.h"

/// Bundled files.
static NSString *const kAssets[BOOK_ASSET_COUNT] = {
    [BOOK_ASSET_SOURCE_SERIF] = @"source-serif.ttf",
    [BOOK_ASSET_GELASIO] = @"gelasio.ttf",
    [BOOK_ASSET_BASKERVVILLE] = @"baskervville.ttf",
    [BOOK_ASSET_VOLLKORN] = @"vollkorn.ttf",
    [BOOK_ASSET_GARAMOND] = @"garamond.ttf",
    [BOOK_ASSET_LORA] = @"lora.ttf",
    [BOOK_ASSET_PLAYFAIR] = @"playfair.ttf",
    [BOOK_ASSET_INTER] = @"inter.ttf",
    [BOOK_ASSET_FIGTREE] = @"figtree.ttf",
    [BOOK_ASSET_JOST] = @"jost.ttf",
    [BOOK_ASSET_CABIN] = @"cabin.ttf",
    [BOOK_ASSET_YSABEAU] = @"ysabeau.ttf",
    [BOOK_ASSET_ARIMO] = @"arimo.ttf",
    [BOOK_ASSET_NUNITO] = @"nunito.ttf",
    [BOOK_ASSET_ROUNDED] = @"rounded.ttf",
    [BOOK_ASSET_JETBRAINS_MONO] = @"jetbrains-mono.ttf",
    [BOOK_ASSET_BITTER] = @"bitter.ttf",
    [BOOK_ASSET_COURIER_PRIME] = @"courier-prime.ttf",
    [BOOK_ASSET_ITALIC] = @"italic.ttf",
    [BOOK_ASSET_INITIAL_SERIF] = @"initial-serif.ttf",
    [BOOK_ASSET_INITIAL_SANS] = @"initial-sans.ttf",
    [BOOK_ASSET_TEXT] = @"text.ttf",
    [BOOK_ASSET_TEXT_MORE] = @"text-more.ttf",
    [BOOK_ASSET_HAN] = @"han.ttf",
    [BOOK_ASSET_HANGUL] = @"hangul.ttf",
    [BOOK_ASSET_EDGE_TOP] = @"edge-top.png",
    [BOOK_ASSET_EDGE_BOTTOM] = @"edge-bottom.png",
    [BOOK_ASSET_WEAR_TOP] = @"wear-top.png",
    [BOOK_ASSET_WEAR_BOTTOM] = @"wear-bottom.png",
    [BOOK_ASSET_MARBLE] = @"marble.png",
};

/// No book shows its cover larger than this, so larger ones are reduced before they are copied.
static const size_t kLargestCover = 1200;

@implementation LWBook

- (void)setCover:(CGImageRef)cover {
    CGImageRetain(cover);
    CGImageRelease(_cover);
    _cover = cover;
}

- (void)dealloc {
    CGImageRelease(_cover);
}

- (CGFloat)spineFootForWidth:(CGFloat)width {
    const book_info info = {.id = self.identifier.UTF8String ?: "", .binding = self.binding};
    return book_spine_foot(&info, (float)width);
}

- (uint32_t)buttonColorFilled:(BOOL)filled state:(book_button_state)state {
    const book_info info = {.id = self.identifier.UTF8String ?: "", .binding = self.binding, .color = self.groundColor, .ink = self.inkColor,
        .contents = self.hasContents};
    return book_button_color(&info, filled, state);
}

- (id)copyWithZone:(NSZone *)zone {
    LWBook *copy = [[LWBook allocWithZone:zone] init];
    copy.identifier = self.identifier;
    copy.title = self.title;
    copy.text = self.text;
    copy.creator = self.creator;
    copy.groundColor = self.groundColor;
    copy.inkColor = self.inkColor;
    copy.binding = self.binding;
    copy.english = self.english;
    copy.wear = self.wear;
    copy.note = self.note;
    copy.shortNote = self.shortNote;
    copy.live = self.live;
    copy.strongNote = self.strongNote;
    copy.controlsHeight = self.controlsHeight;
    copy.titleReserve = self.titleReserve;
    copy.hasContents = self.hasContents;
    copy.paperColor = self.paperColor;
    copy.cover = self.cover;
    return copy;
}

@end

@interface LWBookButton ()
@property (nonatomic) CGRect frame;
@property (nonatomic, getter=isFilled) BOOL filled;
@property (nonatomic) NSArray *labels;
@property (nonatomic, copy) NSArray<NSString *> *titles;
@end

@implementation LWBookButton
@end

@interface LWBookFront ()
@property (nonatomic) id image;
@property (nonatomic, nullable) id textImage;
@property (nonatomic) book_layout layout;
@property (nonatomic) NSArray<LWBookButton *> *buttons;
@property (nonatomic) BOOL buttonsFit;
@end

@implementation LWBookFront
@end

/// Paints into fresh pixels. The arguments are width, height, pixels per point and the pixels.
typedef bool (^LWPaint)(float width, float height, float scale, uint8_t *pixels);

@implementation LWBookRenderer {
    dispatch_queue_t _queue; // The C library works with one book at a time, so only this queue calls it
    BOOL _loaded;
    CTFontRef _buttonFont;
    CGImageRef _cover;       // The cover the library holds at the moment
    CGColorSpaceRef _screen; // The colors all pictures are delivered in, or NULL for sRGB
}

+ (LWBookRenderer *)sharedRenderer {
    static LWBookRenderer *renderer;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ renderer = [[LWBookRenderer alloc] initPrivately]; });
    return renderer;
}

- (instancetype)initPrivately {
    if ((self = [super init])) {
        _queue = dispatch_queue_create("work.layered.books",
                                       dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    }
    return self;
}

#pragma mark - Painting

- (void)useColorsOfScreen:(CGColorSpaceRef)space {
    CGColorSpaceRetain(space);
    dispatch_async(_queue, ^{
        CGColorSpaceRelease(self->_screen);
        self->_screen = space;
    });
}

- (void)paintSpineOfBook:(LWBook *)book size:(CGSize)size scale:(CGFloat)scale completion:(void (^)(id, CGFloat))completion {
    LWBook *copy = [book copy];
    dispatch_async(_queue, ^{
        const book_info info = [self prepare:copy];
        const id image = [self imageOfSize:size scale:scale paint:^bool(float w, float h, float s, uint8_t *pixels) {
            return book_paint_spine(&info, w, h, s, pixels);
        }];
        const CGFloat end = image ? book_spine_title_end(&info, (float)size.width, (float)size.height) : 0;
        dispatch_async(dispatch_get_main_queue(), ^{ completion(image, end); });
    });
}

- (void)paintFrontOfBook:(LWBook *)book
                    size:(CGSize)size
                   scale:(CGFloat)scale
            buttonTitles:(NSArray<NSArray<NSString *> *> *)titles
                  filled:(NSUInteger)filled
              completion:(void (^)(LWBookFront *))completion {
    LWBook *copy = [book copy];
    dispatch_async(_queue, ^{
        LWBookFront *front = [self frontOfBook:copy size:size scale:scale buttonTitles:titles filled:filled];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(front); });
    });
}

- (LWBookFront *)frontOfBook:(LWBook *)book
                        size:(CGSize)size
                       scale:(CGFloat)scale
                buttonTitles:(NSArray<NSArray<NSString *> *> *)titles
                      filled:(NSUInteger)filled {
    const book_info info = [self prepare:book];
    LWBookFront *front = [LWBookFront new];
    __block book_layout layout = {0};
    id image = nil;
    NSData *places = nil;
    // How many rows the buttons take shows only once the binding has told how much room it leaves them.
    float needed = BOOK_BUTTON_HEIGHT, room = 0;
    while (needed > room && needed <= size.height) {
        room = needed;
        image = [self imageOfSize:size scale:scale paint:^bool(float w, float h, float s, uint8_t *pixels) {
            return book_paint_front(&info, w, h, s, room, &layout, pixels);
        }];
        if (!image) {
            return nil;
        }
        BOOL fits = YES;
        places = [self placesOfTitles:titles in:&layout fit:&fits];
        front.buttonsFit = fits;
        const book_button *last = places ? (const book_button *)places.bytes + titles.count - 1 : NULL;
        needed = last ? last->box.y + last->box.h - roundf(layout.actions.y) : 0;
    }
    if (!image) {
        return nil;
    }
    front.image = image;
    front.layout = layout;
    front.textImage = [self imageOfSize:CGSizeMake(layout.text.w, book.hasContents ? layout.text.h : layout.text_height) scale:scale
                                  paint:^bool(float w, float h, float s, uint8_t *pixels) { return book_paint_text(&info, w, h, s, pixels); }];
    [self addButtonsWithTitles:titles places:places filled:filled toFront:front ofBook:book scale:scale];
    return front;
}

/// Loads the assets once and hands the cover over. The strings stay valid as long as the book does.
- (book_info)prepare:(LWBook *)book {
    if (!_loaded) {
        _loaded = YES;
        for (int i = 0; i < BOOK_ASSET_COUNT; i++) {
            NSData *data = [self assetNamed:kAssets[i]];
            if (!book_load((book_asset)i, data.bytes, data.length)) {
                NSLog(@"The bundled file %@ cannot be read.", kAssets[i]);
            }
        }
        CTFontDescriptorRef descriptor =
            CTFontManagerCreateFontDescriptorFromData((__bridge CFDataRef)[self assetNamed:kAssets[BOOK_BUTTON_FONT]]);
        if (descriptor) {
            _buttonFont = CTFontCreateWithFontDescriptor(descriptor, BOOK_BUTTON_TEXT, NULL);
            CFRelease(descriptor);
        }
    }
    [self useCover:book.cover];
    return (book_info){
        .id = book.identifier.UTF8String ?: "",
        .title = book.title.UTF8String ?: "",
        .text = book.text.UTF8String ?: "",
        .creator = book.creator.UTF8String,
        .color = book.groundColor,
        .ink = book.inkColor,
        .binding = book.binding,
        .wear = (float)book.wear,
        .english = book.isEnglish,
        .note = book.note.UTF8String,
        .short_note = book.isShortNote,
        .live = book.isLive,
        .strong_note = book.isStrongNote,
        .controls = (float)book.controlsHeight,
        .reserve = (float)book.titleReserve,
        .contents = book.hasContents,
        .paper = book.paperColor,
    };
}

- (NSData *)assetNamed:(NSString *)name {
    return [NSData dataWithContentsOfURL:[SWIFTPM_MODULE_BUNDLE URLForResource:name withExtension:nil subdirectory:@"Resources"]];
}

- (void)useCover:(CGImageRef)cover {
    if (cover && cover == _cover) {
        return;
    }
    CGImageRetain(cover);
    CGImageRelease(_cover);
    _cover = cover;
    const size_t width = cover ? CGImageGetWidth(cover) : 0, height = cover ? CGImageGetHeight(cover) : 0;
    if (width == 0 || height == 0) {
        book_use_cover(NULL, 0, 0);
        return;
    }
    const double factor = fmin(1, (double)kLargestCover / (double)MAX(width, height));
    const size_t w = MAX(1, (size_t)lround((double)width * factor)), h = MAX(1, (size_t)lround((double)height * factor));
    NSMutableData *pixels = [NSMutableData dataWithLength:w * h * 4];
    CGContextRef context = [self contextWithPixels:pixels.mutableBytes width:w height:h];
    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), cover);
    CGContextRelease(context);
    book_use_cover(pixels.bytes, (int)w, (int)h);
}

#pragma mark - Buttons

/// One `book_button` for each button, or `nil` without buttons and without their font.
- (NSData *)placesOfTitles:(NSArray<NSArray<NSString *> *> *)titles in:(const book_layout *)layout fit:(BOOL *)fit {
    const size_t count = titles.count;
    if (count == 0 || !_buttonFont) {
        return nil;
    }
    NSMutableData *labels = [NSMutableData dataWithLength:count * 2 * sizeof(char *)];
    NSMutableData *places = [NSMutableData dataWithLength:count * sizeof(book_button)];
    const char **label = labels.mutableBytes;
    for (size_t i = 0; i < count; i++) {
        label[i * 2] = titles[i].firstObject.UTF8String;
        label[i * 2 + 1] = titles[i].lastObject.UTF8String;
    }
    const book_row row = book_place_buttons(layout, label, (int)count, places.mutableBytes);
    *fit = row != BOOK_ROW_TOO_LARGE;
    return row == BOOK_ROW_FAILED ? nil : places;
}

- (void)addButtonsWithTitles:(NSArray<NSArray<NSString *> *> *)titles
                      places:(NSData *)places
                      filled:(NSUInteger)filled
                     toFront:(LWBookFront *)front
                      ofBook:(LWBook *)book
                       scale:(CGFloat)scale {
    front.buttons = @[];
    if (!places) {
        return;
    }
    const book_button *place = places.bytes;
    const book_info info = [self prepare:book];
    uint32_t ground = 0, ink = 0;
    book_text_colors(&info, &ground, &ink);
    NSMutableArray<LWBookButton *> *buttons = [NSMutableArray array];
    for (size_t i = 0; i < titles.count; i++) {
        LWBookButton *button = [LWBookButton new];
        button.frame = CGRectMake(place[i].box.x, place[i].box.y, place[i].box.w, place[i].box.h);
        button.filled = i == filled;
        const uint32_t color = button.isFilled ? ground : ink;
        button.labels = @[[self label:titles[i].firstObject on:&place[i] color:color scale:scale],
                          [self label:titles[i].lastObject on:&place[i] color:color scale:scale]];
        button.titles = @[titles[i].firstObject, titles[i].lastObject];
        [buttons addObject:button];
    }
    front.buttons = buttons;
}

/// The lettering stands in the middle by its own width, because a sign the font lacks comes from another one here.
- (id)label:(NSString *)title on:(const book_button *)place color:(uint32_t)color scale:(CGFloat)scale {
    CGContextRef context = [self contextWithPixels:NULL
                                             width:(size_t)lround(place->box.w * scale)
                                            height:(size_t)lround(place->box.h * scale)];
    CGContextScaleCTM(context, scale, scale);
    CGContextSetShouldSmoothFonts(context, false);
    CGColorRef ink = CGColorCreateSRGB(((color >> 16) & 255) / 255., ((color >> 8) & 255) / 255., (color & 255) / 255., 1);
    NSAttributedString *text = [[NSAttributedString alloc] initWithString:title attributes:@{
        (id)kCTFontAttributeName : (__bridge id)_buttonFont,
        (id)kCTForegroundColorAttributeName : (__bridge id)ink,
    }];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    const double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CGContextSetTextPosition(context, round(place->box.w - width) / 2, place->box.h - place->baseline);
    CTLineDraw(line, context);
    CGImageRef image = CGBitmapContextCreateImage(context);
    CFRelease(line);
    CGColorRelease(ink);
    CGContextRelease(context);
    return [self pictureForScreen:image];
}

#pragma mark - Pixels

/// Context with the pixel order of the library. Without pixels it brings its own.
- (CGContextRef)contextWithPixels:(void *)pixels width:(size_t)width height:(size_t)height CF_RETURNS_RETAINED {
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(pixels, width, height, 8, width * 4, space,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    return context;
}

/// Takes a picture over and returns it in the colors of the screen, or as it is where there is nothing to convert.
- (id)pictureForScreen:(CGImageRef CF_CONSUMED)image {
    if (!image || !_screen || CFEqual(CGImageGetColorSpace(image), _screen)) {
        return CFBridgingRelease(image);
    }
    const size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
    CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, width * 4, _screen,
                                                 (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    // A screen whose colors no bitmap can have leaves the conversion to Core Animation.
    if (!context) {
        return CFBridgingRelease(image);
    }
    CGContextSetBlendMode(context, kCGBlendModeCopy);
    CGContextDrawImage(context, CGRectMake(0, 0, (CGFloat)width, (CGFloat)height), image);
    CGImageRef converted = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    if (!converted) {
        return CFBridgingRelease(image);
    }
    CGImageRelease(image);
    return CFBridgingRelease(converted);
}

/// Wraps painted pixels, and converts them only for a screen with other colors.
- (id)imageOfSize:(CGSize)size scale:(CGFloat)scale paint:(LWPaint)paint {
    // The library checks the exact limits, this keeps the conversion to a pixel count defined
    if (!(size.width > 0 && size.width <= 4096 && size.height > 0 && size.height <= 8192 && scale > 0 && scale <= 4)) {
        return nil;
    }
    const size_t width = (size_t)lround(size.width * scale), height = (size_t)lround(size.height * scale);
    NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
    if (!paint((float)size.width, (float)size.height, (float)scale, pixels.mutableBytes)) {
        return nil;
    }
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef image = CGImageCreate(width, height, 8, 32, width * 4, space,
                                     (CGBitmapInfo)kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little, provider, NULL, false,
                                     kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return [self pictureForScreen:image];
}

@end
