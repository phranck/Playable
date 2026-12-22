#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// One main-queue consumer of a shared cover. Canceling it leaves other consumers intact.
@interface LWArtworkRequest : NSObject
/// Catalog generation at the last binding. A failed transfer belongs to this revision.
@property (nonatomic) NSUInteger revision;
/// An exact compact hit supplies a lazy cover immediately while the worker prepares the final bitmap.
@property (nonatomic, weak, readonly, nullable) UIImage *thumbnailPreview;
/// Stops delivery and releases any pending speculative work. Safe to repeat on the main queue.
- (void)cancel;
@end

/// The catalog and details share encoded responses and keep separate decoded sizes.
@interface LWArtworkLoader : NSObject
/// The application loader. Its memory cache starts empty and can evict images under pressure.
@property (class, nonatomic, readonly) LWArtworkLoader *shared;

/**
 Looks up both sources before starting a transfer. Call on the main queue.
 @param sources Ordered cover candidates.
 @param pixels Maximum decoded edge, in physical pixels.
 @returns A decoded image for this size, or `nil` on a miss.
 */
- (nullable UIImage *)imageForSources:(NSArray<NSURL *> *)sources pixels:(NSUInteger)pixels;

/**
 Borrows a differently sized cover while the exact image is being prepared.
 @param sources Current binding's validated candidates, in quality order.
 @returns A still-live image, or `nil` if all matching images have been released.
 */
- (nullable UIImage *)previewForSources:(NSArray<NSURL *> *)sources;

/**
 Checks for a compact thumbnail or a pending restore before choosing the first source.
 @param url Original or fallback URL.
 @param pixels Exact requested edge in physical pixels.
 @returns Whether this size can use the local restore path on the main queue.
 */
- (BOOL)hasThumbnailForURL:(NSURL *)url pixels:(NSUInteger)pixels;

/**
 Allows a visible cell to join a prefetched fallback synchronously.
 @param url Validated source whose most recent failure may be cached.
 @param revision Current catalog generation, initially zero.
 @returns Whether this source already failed in this generation.
 */
- (BOOL)failedURL:(NSURL *)url revision:(NSUInteger)revision;

/**
 Restores a compact thumbnail or shares a transfer for one source. Call on the main queue.
 @param url Validated HTTPS URL for the original or its fallback.
 @param pixels Positive maximum edge in physical pixels.
 @param revision Current successful catalog load, starting at zero.
 @param prefetch Speculative consumers have lower priority than visible images.
 @param completion Receives a decoded image or `nil` on failure on the main queue.
 @returns A cancellable subscription. Known failures skip HTTP for this revision.
 */
- (LWArtworkRequest *)loadURL:(NSURL *)url pixels:(NSUInteger)pixels revision:(NSUInteger)revision
                     prefetch:(BOOL)prefetch completion:(void (^)(UIImage * _Nullable image))completion;
@end
NS_ASSUME_NONNULL_END
