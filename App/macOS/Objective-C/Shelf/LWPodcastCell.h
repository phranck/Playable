//
//  LWPodcastCell.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWPillButton.h"
#import "LWPodcastCoverView.h"
#import "LWShelfHotspot.h"
#import "LWShelfSource.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Shows one podcast inside a sheet and can be given another one at any time, so long lists need only a few of them.

 This class brings the cover, the area that reacts and the menu. A subclass adds the rest.
 */
@interface LWPodcastCell : NSView

/**
 A cell without a podcast.

 @param size   Its size in points.
 @param source Delivers covers and carries out what the listener asks for.
 @param edge   The edge of the cover in points.
 @param radius The radius of the cover's corners in points.
 @return The cell.
 */
- (instancetype)initWithSize:(NSSize)size source:(id<LWShelfSource>)source coverEdge:(CGFloat)edge radius:(CGFloat)radius NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

@property (nonatomic, readonly) id<LWShelfSource> source;
@property (nonatomic, readonly) LWPodcastCoverView *cover;
/// Covers the whole cell. Buttons of a subclass lie above it.
@property (nonatomic, readonly) LWShelfHotspot *hotspot;

/// Subscribes and unsubscribes. `nil` until `-addSubscribeButton`.
@property (nonatomic, readonly, nullable) LWPillButton *subscribe;

/// Plays and pauses what is on air. Hidden whilst nothing is, and `nil` until `-addPlayButtonWithEdge:`.
@property (nonatomic, readonly, nullable) LWPillButton *play;

/// Adds the button above the area that reacts. A subclass gives it its place and its color.
- (void)addSubscribeButton;

/**
 Adds the same button as a sign on the cover. It is only seen below the pointer and the focus.

 @param edge Its width and height in points. A subclass gives it its place.
 */
- (void)addSubscribeButtonOnCoverWithEdge:(CGFloat)edge;

/**
 Adds the button that plays and pauses, on the cover. It is only seen below the pointer and the focus.

 @param edge Its width and height in points. A subclass gives it its place.
 */
- (void)addPlayButtonWithEdge:(CGFloat)edge;

/// What is shown. Setting it again shows what has changed.
@property (nonatomic, strong, nullable) LWShelfPodcast *podcast;

/// What somebody searches for. A subclass marks it in the name.
@property (nonatomic, copy, nullable) NSString *searchedText;

/// Called with the ID of the podcast when the cell is pressed.
@property (nonatomic, copy, nullable) void (^open)(NSString *identifier);

/// Whether nothing may move by itself or grow.
@property (nonatomic, readonly) BOOL prefersNoMotion;

/// Shows the podcast. A subclass calls the inherited one first.
- (void)refresh;

/// Shows the pointer. A subclass decides how.
- (void)pointerIsOver:(BOOL)isOver down:(BOOL)isDown;

@end

NS_ASSUME_NONNULL_END
