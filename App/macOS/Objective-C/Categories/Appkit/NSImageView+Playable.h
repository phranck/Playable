//
//  Created by Frank Gregor on 30/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

@class LWChannel;

@interface NSImageView (Playable)

/**
 An image view with the rounding the grid uses, clipped to its corners and scaling its image to fit.

 Used wherever cover art appears, so the rounding stays the same across the grid item, the detail
 view and the no-stream placeholder.
 */
+ (nonnull instancetype)playableRoundedImageView;

/// Invalidates earlier loads and animations, even when the podcast has the same identifier.
- (nonnull NSObject *)beginCoverRequest;
/// Checks the identity of the load before applying a cover or a color derived from it.
- (BOOL)isCurrentCoverRequest:(nonnull NSObject *)request;
- (void)crossfadeToImage:(nonnull NSImage *)toImage completion:(nullable void (^)(void))completion;

/**
 Loads a podcast's cover into this view, showing `placeholderImage` until it arrives.

 Where the cover comes from is decided in `+[NSImage loadCoverOfChannel:...]`. A cover already in memory
 replaces the placeholder straight away, and so does one out of the HTTP cache. `animated` decides how a
 cover arrives over the network: it fades the view out, swaps and fades it back in, which is what the grid
 wants while a cover is already on screen. A view that is still being built passes `NO` and swaps
 directly.

 @param channel          The podcast. Nil leaves the placeholder in place.
 @param pointEdge        The edge this view draws the cover at, in points, which is what it is decoded to.
 @param placeholderImage Shown until the download finishes.
 @param animated         Whether a cover from the network fades in over the one already shown.
 */
- (void)setCoverOfChannel:(nullable LWChannel *)channel drawnAt:(CGFloat)pointEdge placeholder:(nonnull NSImage *)placeholderImage animated:(BOOL)animated;

@end
