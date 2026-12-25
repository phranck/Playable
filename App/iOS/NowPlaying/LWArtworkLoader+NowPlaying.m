#import "LWArtworkLoader+NowPlaying.h"
#import "LWChannel.h"
#import <MediaPlayer/MPMediaItem.h>

/// Bound the decoded cover when the catalog has no image to lend at any size.
static const NSUInteger LWNowPlayingPixels = 1024;
/// The catalog serves both cover variants over HTTPS.
static NSString *const LWCoverScheme = @"https";

/**
 Keep the decoded frame independent of subsequent changes to the current podcast.
 @param image Display-ready cover from the shared loader.
 @returns Artwork whose size requests never need a second transfer.
 */
static MPMediaItemArtwork *LWMediaArtwork(UIImage *image) {
    return [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size requestHandler:^UIImage *(CGSize size) {
        if (CGSizeEqualToSize(size, image.size) || size.width <= 0 || size.height <= 0) return image;
        return [image imageByPreparingThumbnailOfSize:size] ?: image;
    }];
}

@implementation LWArtworkRequest (NowPlaying)
@end

@implementation LWArtworkLoader (NowPlaying)

/// Distinct HTTPS sources in the same order as the catalog's `LWArtworkView`.
- (NSArray *)coverSourcesForChannel:(LWChannel *)channel {
    /// A shared original and thumbnail need only one attempt.
    NSMutableOrderedSet<NSURL *> *sources = NSMutableOrderedSet.new;
    for (id candidate in @[channel.coverartURL ?: NSNull.null, channel.coverartThumbnail200URL ?: NSNull.null]) {
        if (![candidate isKindOfClass:NSURL.class]) continue;
        /// Reject malformed addresses before subscribing to the shared scheduler.
        NSURL *url = candidate;
        if (url.host.length && !url.user && !url.password && [url.scheme.lowercaseString isEqual:LWCoverScheme]) [sources addObject:url];
    }
    return sources.array;
}

/// A differently sized image from the same URL also avoids another transfer.
- (MPMediaItemArtwork *)cachedArtworkForSource:(NSURL *)source {
    UIImage *cached = [self imageForSources:@[source] pixels:LWNowPlayingPixels] ?: [self previewForSources:@[source]];
    return cached ? LWMediaArtwork(cached) : nil;
}

- (id<LWNowPlayingCoverRequest>)loadArtworkForSource:(NSURL *)source revision:(NSUInteger)revision
                                          completion:(void (^)(MPMediaItemArtwork *))completion {
    return [self loadURL:source pixels:LWNowPlayingPixels revision:revision prefetch:NO completion:^(UIImage *image) {
        completion(image ? LWMediaArtwork(image) : nil);
    }];
}

@end
