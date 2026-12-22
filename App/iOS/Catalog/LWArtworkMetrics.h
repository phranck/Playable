#import <Foundation/Foundation.h>

#if DEBUG && TARGET_OS_IOS && !TARGET_OS_SIMULATOR
/// Only an installed debug app may collect statistics. No other session uses this delegate.
@interface LWArtworkMetrics : NSObject <NSURLSessionTaskDelegate>
/// Returns `nil` outside Playable. Each process starts with zero counts.
@property (class, nonatomic, readonly, nullable) LWArtworkMetrics *shared;
/// Records one decoded cache hit on the main queue.
- (void)hit;
/// Records one successful compact decode shared by all subscribers of that size.
- (void)thumbnailHit;
/// Records one call to Image I/O, independently of response origin.
- (void)decode;
/// Records one speculative binding, including a cache hit.
- (void)prefetch;
/// Records a new consumer joining a pending or active source.
- (void)join;
@end
#define LWArtworkCount(event) [LWArtworkMetrics.shared event]
#else
#define LWArtworkCount(event) ((void)0)
#endif
