//
//  Created by Frank Gregor on 30/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>

#import "NSImageView+Playable.h"
#import <objc/runtime.h>

#import "LWChannel.h"
#import "LWImageCache.h"

static const NSTimeInterval kImageFadeDuration = 0.15;

@implementation NSImageView (Playable)

+ (instancetype)playableRoundedImageView {
    let imageView = [[self alloc] initWithFrame:NSZeroRect];
    imageView.translatesAutoresizingMaskIntoConstraints = NO;
    imageView.wantsLayer = YES;
    imageView.layer.cornerRadius = kLWCornerRadius;
    imageView.layer.masksToBounds = YES;
    imageView.imageScaling = NSImageScaleProportionallyUpOrDown;

    return imageView;
}

static const void *kCoverRequestKey = &kCoverRequestKey;
static const void *kCoverOverlayKey = &kCoverOverlayKey;

- (NSObject *)beginCoverRequest {
    let request = NSObject.new;
    objc_setAssociatedObject(self, kCoverRequestKey, request, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [self removeCoverOverlay];
    [self.layer removeAnimationForKey:@"opacity"];
    self.alphaValue = 1;
    return request;
}

- (BOOL)isCurrentCoverRequest:(NSObject *)request {
    return objc_getAssociatedObject(self, kCoverRequestKey) == request;
}

- (void)removeCoverOverlay {
    NSImageView *overlay = objc_getAssociatedObject(self, kCoverOverlayKey);
    objc_setAssociatedObject(self, kCoverOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [overlay removeFromSuperview];
}

- (void)crossfadeToImage:(nonnull NSImage *)toImage completion:(nullable void (^)(void))completion {
    NSParameterAssert(toImage != nil);

    [self removeCoverOverlay];
    NSImageView *_overlay = [NSImageView new];
    objc_setAssociatedObject(self, kCoverOverlayKey, _overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    _overlay.imageScaling     = NSImageScaleProportionallyUpOrDown;
    _overlay.autoresizingMask = self.autoresizingMask;
    _overlay.wantsLayer       = YES;
    _overlay.frame            = self.frame;
    _overlay.image            = toImage;
    _overlay.alphaValue       = 0.0;

    // The same shape as the view it is laid over. Without this a round cover crossfades through a
    // square one, which is what is on screen for the length of the fade.
    _overlay.clipsToBounds       = YES;
    _overlay.layer.cornerRadius  = self.layer.cornerRadius;
    _overlay.layer.maskedCorners = self.layer.maskedCorners;
    [self.superview addSubview:_overlay];

    __weak typeof(self) weakSelf = self;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = .65;

        weakSelf.animator.alphaValue = 0.0;
        _overlay.animator.alphaValue = 1.0;

    } completionHandler:^{
        let view = weakSelf;
        if (objc_getAssociatedObject(view, kCoverOverlayKey) != _overlay) {
            [_overlay removeFromSuperview];
            return;
        }
        view.image = [toImage copy];
        view.alphaValue = 1.0;
        [view removeCoverOverlay];

        if (completion) {
            completion();
        }
    }];
}

- (void)loadCover:(LWChannel *)channel drawnAt:(CGFloat)edge placeholder:(NSImage *)placeholder
         prefetch:(LWImageAsyncPrefetchHandler)prefetch completion:(LWImageAsyncLoadCompletion)completion {
    [NSImage loadCoverOfChannel:channel drawnAt:edge placeholderImage:placeholder prefetchHandler:prefetch fetchCompletion:completion];
}

- (void)setCoverOfChannel:(LWChannel *)channel drawnAt:(CGFloat)pointEdge placeholder:(NSImage *)placeholderImage animated:(BOOL)animated {
    let requested = [self beginCoverRequest];

    if (!channel) {
        self.image = placeholderImage;
        return;
    }

    @weakify(self);
    [self loadCover:channel drawnAt:pointEdge placeholder:placeholderImage
           prefetch:^(NSImage *cachedImage) {
                    @strongify(self);
                    if (![self isCurrentCoverRequest:requested]) {
                        return;
                    }
                    self.image = cachedImage;
                }
         completion:^(NSImage *fetchedImage, BOOL isCached) {
                    @strongify(self);
                    if (![self isCurrentCoverRequest:requested]) {
                        return;
                    }

                    // Only what arrives over the network fades in. A cover out of the HTTP cache is there
                    // within a frame, and fading it would look like a download on every launch.
                    if (animated && !isCached) {
                        [self fadeToImage:fetchedImage request:requested];
                    }
                    else {
                        self.image = fetchedImage;
                    }
                }];
}

- (void)fadeCoverToAlpha:(CGFloat)alpha completion:(dispatch_block_t)completion {
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kImageFadeDuration;
        context.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
        self.animator.alphaValue = alpha;
    } completionHandler:completion];
}

// Reuse can happen between the download and the moment the view becomes transparent.
- (void)fadeToImage:(NSImage *)image request:(NSObject *)request {
    @weakify(self);
    [self fadeCoverToAlpha:0 completion:^{
        @strongify(self);
        if (![self isCurrentCoverRequest:request]) return;
        self.image = image;
        [self fadeCoverToAlpha:1 completion:nil];
    }];
}

@end
