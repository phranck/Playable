//
//  LWPodcastCoverView.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfSource.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Shows the cover of a podcast. It can be given another edge later.

 Until it is there, and where there is none, the first letter of the name stands on the color of the book.
 */
@interface LWPodcastCoverView : NSView

/**
 A cover without a podcast.

 @param edge   Its edge in points.
 @param radius The radius of its corners in points.
 @return The view in its size.
 */
- (instancetype)initWithEdge:(CGFloat)edge radius:(CGFloat)radius NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The cover as a `CGImageRef`, or `nil` whilst the letter stands in for it.
@property (nonatomic, readonly, nullable) id picture;

/// Called on the main thread when a cover has arrived.
@property (nonatomic, copy, nullable) dispatch_block_t didArrive;

/**
 Changes the podcast. A cover that is still on its way for another one is dropped.

 @param podcast The podcast.
 @param source  Delivers the cover.
 */
- (void)showPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source;

/**
 Lifts the cover under the pointer, or puts it back.

 @param isRaised   Whether it is lifted.
 @param isAnimated Whether it takes time.
 */
- (void)raise:(BOOL)isRaised animated:(BOOL)isAnimated;

@end

NS_ASSUME_NONNULL_END
