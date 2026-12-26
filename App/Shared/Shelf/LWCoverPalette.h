//
//  LWCoverPalette.h
//  The two colors of every book, taken from its cover and kept.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CoreGraphics/CoreGraphics.h>
#import "LWCoverColors.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Answers which colors a book has.

 The colors are computed once per cover and kept on disk, so the shelf has them at launch before any cover is
 loaded. A coarse picture of the cover is kept with them. The same cover at another size or compression
 therefore keeps its colors, and a new cover gets new ones, whether or not its address changed.

 The colors of up to 2000 podcasts are kept. Beyond that, those unused for longest go first.

 All methods may be called on any thread.
 */
@interface LWCoverPalette : NSObject

/// The palette of the app. It keeps its colors in the caches folder, because they can be computed again.
@property (class, nonatomic, readonly) LWCoverPalette *sharedPalette;

/**
 A palette with a store of its own.

 @param storeURL The file the colors are kept in. A missing or damaged file counts as empty and is replaced
                 with the next cover. `nil` keeps the colors in memory only.
 @return The palette with everything readable from the file.
 */
- (instancetype)initWithStoreURL:(nullable NSURL *)storeURL NS_DESIGNATED_INITIALIZER;

/// Not available, because a palette has to know where it keeps its colors.
- (instancetype)init NS_UNAVAILABLE;

/**
 Tells the palette which book a podcast has where the two identifiers differ, as they do for a live podcast.

 Whether a book is light follows from the identifier of the book, and many who ask for colors only know the podcast.
 The palette remembers it for as long as it lives. Colors kept for another kind of book are computed again as soon as
 a cover is there.

 @param book       The identifier the binding follows from, `LWBook.identifier`.
 @param identifier The identifier the colors are asked for with.
 */
- (void)useBook:(NSString *)book forPodcast:(NSString *)identifier;

/**
 The colors of a podcast's book.

 @param identifier The permanent ID of the podcast. Its colors are kept under it.
 @param name       The name of the podcast. It decides the colors as long as there was never a cover.
 @param cover      The cover at any size, or `NULL` where it is not loaded or there is none. Then the colors
                   of the last cover are the answer.
 @return Ground and lettering.
 */
- (LWCoverColors)colorsForPodcast:(NSString *)identifier name:(NSString *)name cover:(nullable CGImageRef)cover;

@end

NS_ASSUME_NONNULL_END
