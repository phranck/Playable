#import "LWArtworkMetrics.h"

#if DEBUG && TARGET_OS_IOS && !TARGET_OS_SIMULATOR
/// Keep the test runner and other bundles out of the application cache directory.
static NSString *const LWPlayableBundle = @"work.layered.playable-ios";
/// One replaceable snapshot per debug app container.
static NSString *const LWCounterFile = @"PlayableArtworkMetrics.json";
/// Coalesce bursts while still publishing during continuous scrolling.
static const NSTimeInterval LWCounterInterval = 0.5;
/// Only complete image responses can count as a download.
static const NSInteger LWImageResponse = 200;
/// A reported validator response has no new representation.
static const NSInteger LWNotModified = 304;
/// An HTTP success alone does not distinguish an image from an error page.
static NSString *const LWImageMediaType = @"image/";

/// The private serial queue owns both counters and the process-only comparison set.
@implementation LWArtworkMetrics {
    /// Writes and increments share one order even across delegate and UI queues.
    dispatch_queue_t _queue;
    /// Never serialized. Compare original sources across redirects and size changes.
    NSMutableSet<NSURL *> *_downloaded;
    /// At most one delayed snapshot is pending.
    BOOL _scheduled;
    /// All counters start at zero for each process.
    NSUInteger _hits, _thumbnailHits, _decodes, _prefetches, _joins, _diskHits, _network, _downloads, _repeats, _validators;
}

/// Reset the debug snapshot at launch even if the catalog stays empty.
+ (void)load {
    dispatch_async(dispatch_get_main_queue(), ^{ [self shared]; });
}

+ (instancetype)shared {
    /// A single process can own multiple catalog views.
    static LWArtworkMetrics *metrics;
    /// Both the main and URL session queues can request the delegate.
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:LWPlayableBundle] && !NSClassFromString(@"XCTestCase")) {
            metrics = LWArtworkMetrics.new;
        }
    });
    return metrics;
}

/**
 Starts an empty session and replaces any previous snapshot before processing events.
 @returns A collector with a private serial writer.
 */
- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _queue = dispatch_queue_create("work.layered.playable.artwork.metrics", DISPATCH_QUEUE_SERIAL);
    _downloaded = NSMutableSet.new;
    dispatch_async(_queue, ^{ [self publish]; });
    return self;
}

/// The explicit list keeps URLs and transaction metadata out of the file.
- (void)publish {
    _scheduled = NO;
    /// A ratio is derived from these integer counts, including between snapshots.
    NSDictionary *counters = @{@"memoryHits": @(_hits), @"thumbnailHits": @(_thumbnailHits), @"decodes": @(_decodes), @"prefetches": @(_prefetches),
                               @"coalesced": @(_joins), @"diskHits": @(_diskHits), @"networkTransactions": @(_network),
                               @"imageDownloads": @(_downloads), @"repeatImageDownloads": @(_repeats), @"notModified304": @(_validators)};
    /// A failed diagnostic write must never block the UI or change the artwork request.
    NSURL *directory = [NSFileManager.defaultManager URLsForDirectory:NSCachesDirectory inDomains:NSUserDomainMask].firstObject;
    if (!directory) return;
    [[NSJSONSerialization dataWithJSONObject:counters options:0 error:nil] writeToURL:[directory URLByAppendingPathComponent:LWCounterFile]
                                                                                options:NSDataWritingAtomic error:nil];
}

/**
 Serializes updates and schedules a single write after the first change in a burst.
 @param change Updates only in-memory counters or the transient comparison set.
 */
- (void)record:(dispatch_block_t)change {
    dispatch_async(_queue, ^{
        change();
        if (self->_scheduled) return;
        self->_scheduled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, LWCounterInterval * NSEC_PER_SEC), self->_queue, ^{ [self publish]; });
    });
}

- (void)hit { [self record:^{ self->_hits++; }]; }
- (void)thumbnailHit { [self record:^{ self->_thumbnailHits++; }]; }
- (void)decode { [self record:^{ self->_decodes++; }]; }
- (void)prefetch { [self record:^{ self->_prefetches++; }]; }
- (void)join { [self record:^{ self->_joins++; }]; }

/**
 Separates redirects, validators and incomplete transfers from completed image bodies.
 @param session The artwork session.
 @param task Supplies the original source for comparison in memory only.
 @param metrics One entry per transaction. Only an explicit `304` proves revalidation.
 */
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didFinishCollectingMetrics:(NSURLSessionTaskMetrics *)metrics {
    /// `LocalCache` identifies the disk tier only while the session's HTTP memory cache is disabled.
    NSURLCache *cache = session.configuration.URLCache;
    BOOL diskOnly = cache.diskCapacity > 0 && cache.memoryCapacity == 0;
    /// A redirected request can have a different final URL on each visit.
    NSURL *source = task.originalRequest.URL;
    [self record:^{
        for (NSURLSessionTaskTransactionMetrics *transaction in metrics.transactionMetrics) {
            if (diskOnly && transaction.resourceFetchType == NSURLSessionTaskMetricsResourceFetchTypeLocalCache) self->_diskHits++;
            if (transaction.resourceFetchType != NSURLSessionTaskMetricsResourceFetchTypeNetworkLoad) continue;
            self->_network++;
            if (![transaction.response isKindOfClass:NSHTTPURLResponse.class]) continue;
            /// Use the individual response, since a task can also return cached content.
            NSHTTPURLResponse *response = (NSHTTPURLResponse *)transaction.response;
            if (response.statusCode == LWNotModified) self->_validators++;
            if (response.statusCode != LWImageResponse || !transaction.responseEndDate ||
                transaction.countOfResponseBodyBytesReceived <= 0 || transaction.countOfResponseBodyBytesAfterDecoding <= 0 ||
                ![response.MIMEType.lowercaseString hasPrefix:LWImageMediaType]) continue;
            self->_downloads++;
            if (!source) continue;
            if ([self->_downloaded containsObject:source]) self->_repeats++;
            [self->_downloaded addObject:source];
        }
    }];
}
@end
#endif
