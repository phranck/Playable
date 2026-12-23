//
//  LWImageCacheTests.m
//  How large covers are decoded, and how many of them stay in memory.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>

#import "LWPrivateInterfaces.h"
#import "LWChannel.h"
#import "NSImageView+Playable.h"

/// The test controls when the cache, download and fade finish. No window or URL is needed.
@interface LWDeferredCoverView : NSImageView
@property (nonatomic, copy) LWImageAsyncPrefetchHandler prefetch;
@property (nonatomic, copy) LWImageAsyncLoadCompletion download;
@property (nonatomic, copy) dispatch_block_t finishFade;
@end

@implementation LWDeferredCoverView
- (void)loadCover:(LWChannel *)channel drawnAt:(CGFloat)edge placeholder:(NSImage *)placeholder
         prefetch:(LWImageAsyncPrefetchHandler)prefetch completion:(LWImageAsyncLoadCompletion)completion {
    self.prefetch = prefetch;
    self.download = completion;
    prefetch(placeholder);
}

- (void)fadeCoverToAlpha:(CGFloat)alpha completion:(dispatch_block_t)completion {
    self.alphaValue = alpha;
    self.finishFade = completion;
}
@end

/**
 The decoded covers against the grid they are drawn in.

 A cover that falls out of memory is not lost, only decoded again, and until it is the grid shows the
 placeholder and fades the cover in a second time. Nothing fails; the grid just flickers whenever
 somebody scrolls back, which is how the limit being too small was found. A cover decoded larger than it
 is drawn fails nowhere either, and only shows as memory.
 */
@interface LWImageCacheTests : XCTestCase
@end

@implementation LWImageCacheTests

/// The grid on staging on 2026-10-06: 104 covers from a feed and 41 originals loaded for their
/// transparency, all decoded at the size the grid draws them.
static const NSUInteger kGridSizeCovers = 145;

/// The rest of the 472 podcasts, shown with the backend's thumbnail.
static const NSUInteger kThumbnailCovers = 327;

/// A grid cover is 156 points wide, which is 312 pixels on a Retina screen.
static const size_t kGridEdge = 312;

/// What the backend makes its thumbnails at.
static const size_t kThumbnailEdge = 200;

/// What a feed cover typically arrives at, far larger than anything Playable draws.
static const size_t kArrivingEdge = 1400;

- (void)testACoverIsDecodedNoLargerThanItIsDrawn {
    let cache = LWImageCache.sharedInstance;

    let large = [cache imageFromData:[self PNGWithEdge:kArrivingEdge] decodedAt:kGridEdge];
    let small = [cache imageFromData:[self PNGWithEdge:kThumbnailEdge] decodedAt:kGridEdge];

    XCTAssertEqual(CGImageGetWidth([large CGImageForProposedRect:NULL context:nil hints:nil]), kGridEdge,
                   @"a cover is held at more pixels than it is drawn with");
    XCTAssertEqual(CGImageGetWidth([small CGImageForProposedRect:NULL context:nil hints:nil]), kThumbnailEdge,
                   @"a cover smaller than asked for was blown up");
}

- (void)testEveryCoverTheGridShowsStaysInMemory {
    let cache = LWImageCache.sharedInstance;
    let run = NSUUID.UUID.UUIDString;
    NSMutableArray<NSString *> *keys = NSMutableArray.new;

    for (NSUInteger index = 0; index < kGridSizeCovers + kThumbnailCovers; index++) {
        let key = [NSString stringWithFormat:@"test %@ %lu", run, (unsigned long)index];
        let edge = (index < kGridSizeCovers ? kGridEdge : kThumbnailEdge);
        [cache keepImage:[self coverWithEdge:edge] forKey:key];
        [keys addObject:key];
    }

    NSUInteger kept = 0;
    for (NSString *key in keys) {
        if ([cache cachedImageInMemoryForKey:key]) {
            kept++;
        }
    }

    XCTAssertEqual(kept, keys.count, @"scrolling back to the covers that fell out shows the placeholder");
}

- (LWChannel *)channelWithId:(NSString *)identifier {
    let object = [PFObject objectWithClassName:kLWChannelClassName];
    object.objectId = identifier;
    return [LWChannel channelWithObject:object];
}

- (void)testLateCacheAndDownloadCannotReplaceANewerCoverForTheSamePodcast {
    let view = LWDeferredCoverView.new;
    let channel = [self channelWithId:@"fixture-a"];
    [view setCoverOfChannel:channel drawnAt:156 placeholder:NSImage.new animated:YES];
    let prefetch = view.prefetch;
    let download = view.download;
    [view setCoverOfChannel:channel drawnAt:156 placeholder:NSImage.new animated:NO];
    let current = [self coverWithEdge:32];
    view.download(current, YES);
    prefetch([self coverWithEdge:24]);
    download([self coverWithEdge:16], NO);
    XCTAssertEqual(view.image, current);
    XCTAssertNil(view.finishFade);
}

- (void)testReuseDuringFadeKeepsTheNewCoverVisible {
    let view = LWDeferredCoverView.new;
    [view setCoverOfChannel:[self channelWithId:@"fixture-a"] drawnAt:156 placeholder:NSImage.new animated:YES];
    view.download([self coverWithEdge:16], NO);
    let finish = view.finishFade;
    XCTAssertNotNil(finish);
    XCTAssertEqual(view.alphaValue, 0);
    [view setCoverOfChannel:[self channelWithId:@"fixture-b"] drawnAt:156 placeholder:NSImage.new animated:NO];
    let current = [self coverWithEdge:32];
    view.download(current, NO);
    if (finish) finish();
    XCTAssertEqual(view.image, current);
    XCTAssertEqual(view.alphaValue, 1);
}

// MARK: - Helpers

/// A square cover as ImageIO decodes one: opaque, eight bits a channel.
- (NSImage *)coverWithEdge:(size_t)edge {
    let decoded = [self decodedImageWithEdge:edge];
    let cover = [[NSImage alloc] initWithCGImage:decoded size:NSZeroSize];
    CGImageRelease(decoded);

    return cover;
}

/// A square cover as it arrives over the network.
- (NSData *)PNGWithEdge:(size_t)edge {
    let decoded = [self decodedImageWithEdge:edge];
    let representation = [[NSBitmapImageRep alloc] initWithCGImage:decoded];
    CGImageRelease(decoded);

    return [representation representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

- (CGImageRef)decodedImageWithEdge:(size_t)edge CF_RETURNS_RETAINED {
    let space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    let context = CGBitmapContextCreate(NULL, edge, edge, 8, 0, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    let decoded = CGBitmapContextCreateImage(context);

    CGContextRelease(context);
    CGColorSpaceRelease(space);

    return decoded;
}

@end
