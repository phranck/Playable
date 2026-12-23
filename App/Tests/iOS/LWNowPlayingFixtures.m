#import "LWNowPlayingFixtures.h"

/// These direct addresses never enter playlist resolution or a network session.
static NSString *const LWFixtureStream = @"https://example.invalid/live.mp3";
/// Each fixture uses its identity as the final path component.
static NSString *const LWFixtureCovers = @"https://example.invalid/covers";

@implementation LWNowPlayingChannel
+ (instancetype)broadcast {
    /// A synthetic title and creator expose accidental field swaps.
    LWNowPlayingChannel *channel = [[self alloc] initWithObject:nil];
    channel.identifier = NSUUID.UUID.UUIDString;
    channel.titleText = NSUUID.UUID.UUIDString;
    channel.artistText = NSUUID.UUID.UUIDString;
    channel.phase = LWChannelStateLive;
    channel.address = [NSURL URLWithString:LWFixtureStream];
    channel.original = [[NSURL URLWithString:LWFixtureCovers] URLByAppendingPathComponent:channel.identifier];
    return channel;
}
- (NSString *)channelId { return self.identifier; }
- (NSString *)name { return self.titleText; }
- (NSString *)creator { return self.artistText; }
- (NSURL *)streamURL { return self.address; }
- (NSURL *)coverartURL { return self.original; }
- (NSURL *)coverartThumbnail200URL { return self.thumbnail; }
- (LWChannelState)state { return self.phase; }
- (NSInteger)listenerCount { return self.audience; }
- (BOOL)isEnabled { return YES; }
@end

@implementation LWNowPlayingCatalog
- (NSArray<LWChannel *> *)liveChannels { return self.channels; }
- (NSError *)lastError { return nil; }
- (void)publish {
    [NSNotificationCenter.defaultCenter postNotificationName:LWCatalogDidFinishLoadingNotification object:self];
}
@end

@implementation LWNowPlayingStream
- (void)play { self.starts++; }
- (void)stop { self.closed = YES; }
@end

@implementation LWNowPlayingPlayer
- (LWAudioStream *)streamForURL:(NSURL *)url {
    self.attempts++;
    self.latest = [[LWNowPlayingStream alloc] initWithURL:url];
    return self.latest;
}
/// Keep channel selection independent of persistent volume settings.
- (float)initialLocalVolumeForChannel:(LWChannel *)channel { return 1; }
@end

@implementation LWDeferredCover
- (void)cancel { self.canceled = YES; }
@end

@implementation LWNowPlayingLoader
/**
 Match the shared loader's URL order without borrowing an unrelated thumbnail.
 @param sources Validated cover URLs, starting with the preferred candidate.
 @returns The first matching catalog image, or `nil` on a miss.
 */
- (UIImage *)previewForSources:(NSArray<NSURL *> *)sources {
    for (NSURL *source in sources) {
        /// An absent entry lets the next candidate supply the preview.
        UIImage *image = self.previews[source];
        if (image) return image;
    }
    return nil;
}
- (LWArtworkRequest *)loadURL:(NSURL *)url pixels:(NSUInteger)pixels revision:(NSUInteger)revision
                     prefetch:(BOOL)prefetch completion:(void (^)(UIImage *))completion {
    /// Keep a separate handle for each visit to the same URL.
    LWDeferredCover *request = LWDeferredCover.new;
    request.source = url;
    request.revision = revision;
    request.reply = completion;
    [self.requests addObject:request];
    if ([self.failedSource isEqual:url]) completion(nil);
    return request;
}
@end

UIImage *LWTestCover(CGFloat edge) {
    /// The bitmap bounds are independent of the test runner's display scale.
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(edge, edge)];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {}];
}
