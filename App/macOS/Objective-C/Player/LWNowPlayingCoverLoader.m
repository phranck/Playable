#import "LWNowPlayingCoverLoader.h"
#import "LWChannel.h"
#import "LWEpisode.h"
#import "LWImageCache.h"
#import "LWLibraryPodcast.h"
#import <MediaPlayer/MPMediaItem.h>

/// Edge in points. Control Center draws the cover smaller than this, also when expanded.
static const CGFloat LWNowPlayingCoverEdge = 256;

/// The image cache picks among a podcast's addresses itself, so all of them form a single source.
@interface LWNowPlayingCoverSource : NSObject
/// The podcast to load. A catalog refresh can change it in place.
@property (nonatomic, strong, readonly) LWChannel *channel;
/// Identity and addresses at the time of the snapshot, which decide equality.
@property (nonatomic, copy, readonly) NSArray *addresses;
@end

@implementation LWNowPlayingCoverSource

/**
 Snapshots where a podcast's cover comes from.
 @param channel The selected podcast.
 @returns A source equal to an earlier one while no address has changed.
 */
- (instancetype)initWithChannel:(LWChannel *)channel {
    self = [super init];
    if (!self) return nil;
    _channel = channel;
    _addresses = @[channel.channelId ?: NSNull.null, channel.feedURL ?: NSNull.null,
                   channel.coverartThumbnail200URL ?: NSNull.null, channel.coverartURL ?: NSNull.null];
    return self;
}

- (BOOL)isEqual:(id)other {
    return [other isKindOfClass:LWNowPlayingCoverSource.class] && [self.addresses isEqual:[other addresses]];
}

- (NSUInteger)hash { return [self.addresses.firstObject hash]; }

@end

/**
 Wraps a cover for the system, which asks for it on a queue of its own.
 @param image Cover shared with the app's views.
 @returns Artwork that builds its own image per request, or `nil` for an image without pixels.
 */
static MPMediaItemArtwork *LWMediaArtwork(NSImage *image) {
    /// Pixels never change, whereas the shared image belongs to the views on the main thread.
    id pixels = (__bridge id)[image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!pixels) return nil;
    NSSize bounds = image.size;
    return [[MPMediaItemArtwork alloc] initWithBoundsSize:bounds requestHandler:^NSImage *(CGSize size) {
        return [[NSImage alloc] initWithCGImage:(__bridge CGImageRef)pixels size:bounds];
    }];
}

@implementation LWNowPlayingCoverLoader

- (NSArray *)coverSourcesForChannel:(LWChannel *)channel {
    return @[[[LWNowPlayingCoverSource alloc] initWithChannel:channel]];
}

/// Its own cover before that of its podcast, each as an address the feed names.
- (NSArray *)coverSourcesForEpisode:(LWEpisode *)episode ofPodcast:(LWLibraryPodcast *)podcast {
    NSMutableOrderedSet<NSURL *> *sources = NSMutableOrderedSet.new;
    if (episode.cover) [sources addObject:episode.cover];
    if (podcast.cover) [sources addObject:podcast.cover];
    return sources.array;
}

/// The image cache answers from memory through its load call only.
- (MPMediaItemArtwork *)cachedArtworkForSource:(id)source { return nil; }

/// The image cache stays silent when every address fails. The item then keeps no artwork.
- (id<LWNowPlayingCoverRequest>)loadArtworkForSource:(id)source revision:(NSUInteger)revision
                                          completion:(void (^)(MPMediaItemArtwork *))completion {
    if ([source isKindOfClass:NSURL.class]) {
        [LWImageCache.sharedInstance loadFeedCover:source drawnAt:LWNowPlayingCoverEdge completion:^(NSImage *cover) {
            completion(cover ? LWMediaArtwork(cover) : nil);
        }];
        return nil;
    }
    /// Recognized by identity, because the system must not show a stand-in as the podcast's cover.
    NSImage *placeholder = NSImage.new;
    [NSImage loadCoverOfChannel:((LWNowPlayingCoverSource *)source).channel drawnAt:LWNowPlayingCoverEdge placeholderImage:placeholder
                prefetchHandler:^(NSImage *cached) {
        if (cached && cached != placeholder) completion(LWMediaArtwork(cached));
    } fetchCompletion:^(NSImage *fetched, BOOL isCached) {
        completion(LWMediaArtwork(fetched));
    }];
    return nil;
}

@end
