//
//  LWCoverPalette.m
//  The two colors of every book, taken from its cover and kept.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWCoverPalette.h"
#import "Macros.h"
@import LWBooks;

/// The edge in pixels a cover is reduced to before its colors are gathered, as the design asks.
enum { kReducedEdge = 48 };

/// The bytes of a reduced cover.
enum { kReducedLength = kReducedEdge * kReducedEdge * LWCoverColorsBytesPerPixel };

/// The edge in fields of the coarse picture a cover is recognized by.
enum { kSketchEdge = 4 };

/// The edge in pixels of the part of a reduced cover that becomes one field of the sketch.
enum { kFieldEdge = kReducedEdge / kSketchEdge };

/// The channels of a color without alpha: red, green and blue.
enum { kChannelCount = 3 };

/// The bytes of a sketch.
enum { kSketchLength = kSketchEdge * kSketchEdge * kChannelCount };

/// How far a channel of the sketch may differ, out of `255`, before the cover counts as another one. Scaling and
/// compression stay below this.
static const int kSketchTolerance = 8;

/// The most podcasts whose colors are kept, about 150 KB on disk. Beyond it the one unused for longest makes room
/// for the next, and its colors are computed again when its cover is shown.
static const NSUInteger kMaximumEntries = 2000;

/// The file the app keeps its colors in, inside the caches folder.
static NSString *const kStoreName = @"CoverColors.plist";

/// What is kept of a cover, on disk as well. It is packed, so the file contains no padding.
typedef struct __attribute__((packed)) {
    /// When the colors were last asked for, as a count of all uses. A higher number is more recent.
    uint64_t lastUse;
    /// Red, green and blue of the ground.
    uint8_t ground[kChannelCount];
    /// Red, green and blue of the lettering.
    uint8_t ink[kChannelCount];
    /// The mean color of each field of the cover, row by row.
    uint8_t sketch[kSketchLength];
    /// `1` where the colors belong to a book `book_prefers_light()` picks. Entries from before there were light books
    /// are shorter, so they are left out and their colors are computed again.
    uint8_t prefersLight;
} LWCoverEntry;

/// Splits `0xRRGGBB` into its three bytes.
static void LWPack(uint32_t color, uint8_t *bytes) {
    bytes[0] = (uint8_t)(color >> 16);
    bytes[1] = (uint8_t)(color >> 8);
    bytes[2] = (uint8_t)color;
}

/// Joins three bytes to `0xRRGGBB`.
static uint32_t LWUnpack(const uint8_t *bytes) {
    return (uint32_t)bytes[0] << 16 | (uint32_t)bytes[1] << 8 | bytes[2];
}

/// The colors in an entry.
static LWCoverColors LWColorsOfEntry(const LWCoverEntry *entry) {
    return (LWCoverColors){LWUnpack(entry->ground), LWUnpack(entry->ink)};
}

/// When a stored entry was last used.
static uint64_t LWLastUse(NSData *data) {
    LWCoverEntry entry;
    [data getBytes:&entry length:sizeof(entry)];
    return entry.lastUse;
}

/**
 Draws a cover at 48 × 48 pixels in sRGB.
 @param cover  The cover in any size and color space.
 @param pixels Receives `kReducedLength` bytes, multiplied by alpha.
 @return `NO` where the system provides no context to draw in.
 */
static BOOL LWReduceCover(CGImageRef cover, uint8_t *pixels) {
    memset(pixels, 0, kReducedLength);
    let space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    let context = CGBitmapContextCreate(pixels, kReducedEdge, kReducedEdge, 8, kReducedEdge * LWCoverColorsBytesPerPixel, space,
                                        (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGColorSpaceRelease(space);
    if (context == NULL) {
        return NO;
    }

    CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
    CGContextDrawImage(context, CGRectMake(0, 0, kReducedEdge, kReducedEdge), cover);
    CGContextRelease(context);
    return YES;
}

/**
 Reduces a cover further to the sketch it is recognized by.
 @param pixels The reduced cover, `kReducedLength` bytes.
 @param sketch Receives `kSketchLength` bytes.
 */
static void LWSketch(const uint8_t *pixels, uint8_t *sketch) {
    uint32_t sums[kSketchLength] = {0};
    for (int index = 0; index < kReducedEdge * kReducedEdge; index++) {
        let row = index / kReducedEdge / kFieldEdge;
        let column = index % kReducedEdge / kFieldEdge;
        for (int channel = 0; channel < kChannelCount; channel++) {
            sums[(row * kSketchEdge + column) * kChannelCount + channel] += pixels[index * LWCoverColorsBytesPerPixel + channel];
        }
    }
    for (int index = 0; index < kSketchLength; index++) {
        sketch[index] = (uint8_t)(sums[index] / (kFieldEdge * kFieldEdge));
    }
}

/// Whether two sketches of `kSketchLength` bytes show the same cover.
static BOOL LWIsSameCover(const uint8_t *first, const uint8_t *second) {
    for (int index = 0; index < kSketchLength; index++) {
        if (abs(first[index] - second[index]) > kSketchTolerance) {
            return NO;
        }
    }
    return YES;
}

@interface LWCoverPalette ()

/// The file the colors are kept in, or `nil` for memory only.
@property (nonatomic, copy, readonly, nullable) NSURL *storeURL;

/// One `LWCoverEntry` per podcast by its permanent ID. Guarded by `@synchronized (self)`.
@property (nonatomic, strong, readonly) NSMutableDictionary<NSString *, NSData *> *entries;

/// The book of each podcast whose book has another identifier. Guarded by `@synchronized (self)`.
@property (nonatomic, strong, readonly) NSMutableDictionary<NSString *, NSString *> *books;

/// The highest `lastUse` of all entries, `0` without any. Guarded by `@synchronized (self)`.
@property (nonatomic, assign) uint64_t useCount;

/// Writes one after the other, so an older state never replaces a newer one.
@property (nonatomic, strong, readonly) dispatch_queue_t writer;

/// Whether a write is waiting that will include every change up to its start. Initially `NO`, and guarded by
/// `@synchronized (self)`.
@property (nonatomic, assign) BOOL writeIsWaiting;

@end

@implementation LWCoverPalette

+ (LWCoverPalette *)sharedPalette {
    static LWCoverPalette *palette;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        let caches = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
        palette = [[self alloc] initWithStoreURL:[caches URLByAppendingPathComponent:kStoreName]];
    });
    return palette;
}

- (instancetype)initWithStoreURL:(NSURL *)storeURL {
    self = [super init];
    if (!self) return nil;

    _storeURL = [storeURL copy];
    _entries = [self.class entriesAtURL:storeURL];
    _books = [NSMutableDictionary<NSString *, NSString *> new];
    for (NSData *data in _entries.allValues) {
        _useCount = MAX(_useCount, LWLastUse(data));
    }
    _writer = dispatch_queue_create("work.layered.playable.cover-colors",
                                    dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    return self;
}

- (void)useBook:(NSString *)book forPodcast:(NSString *)identifier {
    @synchronized (self) {
        self.books[identifier] = book;
    }
}

- (LWCoverColors)colorsForPodcast:(NSString *)identifier name:(NSString *)name cover:(CGImageRef)cover {
    LWCoverEntry known;
    let isKnown = [self getEntry:&known forPodcast:identifier];
    NSString *book;
    @synchronized (self) {
        book = self.books[identifier] ?: identifier;
    }
    let prefersLight = (uint8_t)book_prefers_light(book.UTF8String);

    uint8_t pixels[kReducedLength];
    if (cover != NULL && LWReduceCover(cover, pixels)) {
        LWCoverEntry entry;
        LWSketch(pixels, entry.sketch);
        if (isKnown && known.prefersLight == prefersLight && LWIsSameCover(known.sketch, entry.sketch)) {
            return LWColorsOfEntry(&known);
        }

        LWCoverColors colors;
        if (LWCoverColorsFromPixels(book, pixels, kReducedEdge * kReducedEdge, &colors)) {
            LWPack(colors.ground, entry.ground);
            LWPack(colors.ink, entry.ink);
            entry.prefersLight = prefersLight;
            [self keepEntry:&entry forPodcast:identifier];
            return colors;
        }
    }
    return isKnown ? LWColorsOfEntry(&known) : LWCoverColorsFromName(book, name);
}

// MARK: - Store

/**
 Reads the entries of a file and leaves out whatever is damaged.
 @param storeURL The file, or `nil`.
 @return The usable entries, none where the file is missing or no property list.
 */
+ (NSMutableDictionary<NSString *, NSData *> *)entriesAtURL:(nullable NSURL *)storeURL {
    let entries = [NSMutableDictionary<NSString *, NSData *> new];
    let data = storeURL ? [NSData dataWithContentsOfURL:storeURL] : nil;
    const id stored = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    if (![stored isKindOfClass:NSDictionary.class]) {
        return entries;
    }

    for (NSString *identifier in (NSDictionary *)stored) {
        const id value = ((NSDictionary *)stored)[identifier];
        if (![value isKindOfClass:NSData.class] || [(NSData *)value length] != sizeof(LWCoverEntry)) {
            continue;
        }

        LWCoverEntry entry;
        [value getBytes:&entry length:sizeof(entry)];
        let colors = LWColorsOfEntry(&entry);
        if (LWCoverColorsContrast(colors.ground, colors.ink) >= LWCoverColorsMinimumContrast) {
            entries[identifier] = value;
        }
    }
    return entries;
}

/**
 Looks up what is kept for a podcast and counts it as used.

 The use reaches the file with the next new cover, so that reading never writes to disk.
 @param entry      Receives the entry. Unchanged where the answer is `NO`.
 @param identifier The permanent ID of the podcast.
 @return Whether there is an entry.
 */
- (BOOL)getEntry:(LWCoverEntry *)entry forPodcast:(NSString *)identifier {
    @synchronized (self) {
        let data = self.entries[identifier];
        if (data == nil) {
            return NO;
        }

        [data getBytes:entry length:sizeof(*entry)];
        [self setEntry:entry forPodcast:identifier];
        return YES;
    }
}

/// Puts an entry in place of the podcast's former one, as the latest used. Call it inside `@synchronized (self)`.
- (void)setEntry:(LWCoverEntry *)entry forPodcast:(NSString *)identifier {
    entry->lastUse = ++self.useCount;
    self.entries[identifier] = [NSData dataWithBytes:entry length:sizeof(*entry)];
}

/// Removes the entry unused for longest. Call it inside `@synchronized (self)`.
- (void)removeLeastRecentEntry {
    NSString *oldest;
    var oldestUse = UINT64_MAX;
    for (NSString *identifier in self.entries) {
        let lastUse = LWLastUse((NSData *)self.entries[identifier]);
        if (oldest == nil || lastUse < oldestUse) {
            oldest = identifier;
            oldestUse = lastUse;
        }
    }
    if (oldest) {
        [self.entries removeObjectForKey:oldest];
    }
}

/// Keeps an entry in place of the podcast's former one and has the file written soon.
- (void)keepEntry:(LWCoverEntry *)entry forPodcast:(NSString *)identifier {
    @synchronized (self) {
        [self.entries removeObjectForKey:identifier];
        while (self.entries.count >= kMaximumEntries) {
            [self removeLeastRecentEntry];
        }
        [self setEntry:entry forPodcast:identifier];

        if (self.storeURL && !self.writeIsWaiting) {
            self.writeIsWaiting = YES;
            dispatch_async(self.writer, ^{
                [self write];
            });
        }
    }
}

/// Writes all entries. Changes made meanwhile lead to one more write, however many there are.
- (void)write {
    NSDictionary *entries;
    @synchronized (self) {
        self.writeIsWaiting = NO;
        entries = [self.entries copy];
    }

    NSError *error;
    let data = [NSPropertyListSerialization dataWithPropertyList:entries format:NSPropertyListBinaryFormat_v1_0 options:0 error:&error];
    [NSFileManager.defaultManager createDirectoryAtURL:(NSURL *)self.storeURL.URLByDeletingLastPathComponent
                           withIntermediateDirectories:YES attributes:nil error:NULL];
    if (![data writeToURL:(NSURL *)self.storeURL options:NSDataWritingAtomic error:&error]) {
        LWLogError(@"The cover colors could not be written: %@", error.localizedDescription);
    }
}

@end
