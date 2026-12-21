//
//  Created by Frank Gregor on 30/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import <QuartzCore/QuartzCore.h>

#import "NSImageView+Podlive.h"
#import <objc/runtime.h>

#import "LWChannel.h"
#import "LWImageCache.h"

static const NSTimeInterval kImageFadeDuration = 0.15;

@implementation NSImageView (Podlive)

+ (instancetype)podliveRoundedImageView {
    let imageView = [[self alloc] initWithFrame:NSZeroRect];
    imageView.translatesAutoresizingMaskIntoConstraints = NO;
    imageView.wantsLayer = YES;
    imageView.layer.cornerRadius = kLWCornerRadius;
    imageView.layer.masksToBounds = YES;
    imageView.imageScaling = NSImageScaleProportionallyUpOrDown;

    return imageView;
}

- (void)crossfadeToImage:(nonnull NSImage *)toImage completion:(nullable void (^)(void))completion {
    NSParameterAssert(toImage != nil);

    __block NSImageView *_overlay = [NSImageView new];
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
        weakSelf.image = [toImage copy];
        weakSelf.alphaValue = 1.0;

        _overlay.alphaValue = 0.0;
        [_overlay removeFromSuperview];
        _overlay = nil;

        if (completion) {
            completion();
        }
    }];
}

// Which podcast this view was last asked to show. A grid reuses its views, so a request that comes
// back late belongs to whatever podcast stood here before, and putting its cover up now would show the
// wrong one.
static const void *kRequestedChannelKey = &kRequestedChannelKey;

- (void)setCoverOfChannel:(LWChannel *)channel drawnAt:(CGFloat)pointEdge placeholder:(NSImage *)placeholderImage animated:(BOOL)animated {
    objc_setAssociatedObject(self, kRequestedChannelKey, channel.channelId, OBJC_ASSOCIATION_COPY_NONATOMIC);

    if (!channel) {
        self.image = placeholderImage;
        return;
    }

    let requested = channel.channelId;

    @weakify(self);
    [NSImage loadCoverOfChannel:channel
                        drawnAt:pointEdge
               placeholderImage:placeholderImage
                prefetchHandler:^(NSImage *cachedImage) {
                    @strongify(self);
                    if (![self isStillWaitingFor:requested]) {
                        return;
                    }
                    self.image = cachedImage;
                }
                fetchCompletion:^(NSImage *fetchedImage, BOOL isCached) {
                    @strongify(self);
                    if (![self isStillWaitingFor:requested]) {
                        return;
                    }

                    // Only what arrives over the network fades in. A cover out of the HTTP cache is there
                    // within a frame, and fading it would look like a download on every launch.
                    if (animated && !isCached) {
                        [self ccn_fadeToImage:fetchedImage];
                    }
                    else {
                        self.image = fetchedImage;
                    }
                }];
}

- (BOOL)isStillWaitingFor:(NSString *)channelId {
    return [objc_getAssociatedObject(self, kRequestedChannelKey) isEqualToString:channelId];
}

// Swapping the image in place would pop, so the view fades out, takes the new image whilst it is
// invisible, and fades back in.
- (void)ccn_fadeToImage:(NSImage *)image {
    let timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

    @weakify(self);
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = kImageFadeDuration;
        context.timingFunction = timingFunction;

        @strongify(self);
        self.animator.alphaValue = 0;

    } completionHandler:^{
        @strongify(self);
        self.image = image;

        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = kImageFadeDuration;
            context.timingFunction = timingFunction;

            @strongify(self);
            self.animator.alphaValue = 1;

        } completionHandler:nil];
    }];
}

@end
