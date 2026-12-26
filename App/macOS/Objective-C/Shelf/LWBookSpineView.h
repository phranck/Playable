//
//  LWBookSpineView.h
//  A book in the shelf, seen from its back.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfHotspot.h"
#import "LWShelfPodcast.h"
#import "LWShortcutRoom.h"
@import LWBooks;

NS_ASSUME_NONNULL_BEGIN

/**
 Shows the finished picture of a spine and, during a broadcast, the button and the bars on it.

 A picture is painted before the shelf moves and never during a motion. The width of a book never changes.
 */
@interface LWBookSpineView : NSView <LWShortcutRoom>

/**
 A spine that shows only its color until its first picture is painted.

 @param podcast The podcast.
 @return The spine without a size.
 */
- (instancetype)initWithPodcast:(LWShelfPodcast *)podcast NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The podcast as it was handed over last.
@property (nonatomic, strong) LWShelfPodcast *podcast;

/// What the renderer needs to know, with the colors of the cover.
@property (nonatomic, readonly) LWBook *book;

/// The areas that can be operated: the spine and below its name the button to listen, or to subscribe to a suggestion.
@property (nonatomic, readonly) LWShelfHotspot *spine, *listen;

/// The finished picture that is seen, or `nil` for a plain color.
@property (nonatomic, readonly, nullable) id picture;

/// Button and bars, as large as the spine. They travel with the book whilst it is pulled out.
@property (nonatomic, readonly) CALayer *controls;

/// Whether the sound of this podcast is playing or connecting.
@property (nonatomic, getter=isListening) BOOL listening;

/// Whether the podcast is only offered. The spine is pale then, and its button subscribes. Shown with the next picture.
@property (nonatomic, getter=isSuggestion) BOOL suggestion;

/// Whether the podcast has a digit of its own. Its lettering then keeps away from where the badge appears. Shown with the next picture.
@property (nonatomic) BOOL hasDigit;

/// Whether the bars may move.
@property (nonatomic, getter=isAwake) BOOL awake;

/// Whether the book left its place. Only the gap remains, and it can still be clicked.
@property (nonatomic, getter=isOut) BOOL out;

/// Whether the podcast left the shelf. The spine stays as a picture without any control until it has faded.
@property (nonatomic, getter=isLeaving) BOOL leaving;

/// The key of the cover that is shown, or `nil` where it has none.
@property (nonatomic, copy, nullable) NSString *coverKey;

/// Whether nothing may move, as macOS asks for with "Reduce motion".
@property (nonatomic) BOOL prefersNoMotion;

/// Whether the book stands a little in front of the others, because it can be heard.
@property (nonatomic, readonly, getter=isForward) BOOL forward;

/// Where the spine stands in the shelf as long as it is upright, in points of the shelf.
@property (nonatomic, readonly) CGRect place;

/// The shadow on the wall. It goes whilst the book is out.
@property (nonatomic, weak, nullable) CALayer *shade;

/// Called when the spine or its button takes the focus, unless a click gave it.
@property (nonatomic, copy, nullable) dispatch_block_t didFocus;

/// Called when the spine has to lie above its neighbors, because its shadow falls on them, and when it ends.
@property (nonatomic, copy, nullable) void (^raise)(BOOL isRaised);

/// How much higher the spine is seen under the pointer right now, `1` at rest.
@property (nonatomic, readonly) CGFloat seenGrowth;

/**
 Paints the picture for a new size, a new state or a new cover, but does not show it yet.

 @param size The coming size of the spine in points.
 @param scale Pixels per point. The view may not be in a window yet.
 @param now  The time the length of a broadcast is counted to.
 @param done Called on the main thread when the picture is there.
 @return `NO` where nothing has to be painted. Then `done` is not called.
 */
- (BOOL)prepareSize:(CGSize)size scale:(CGFloat)scale now:(NSDate *)now completion:(dispatch_block_t)done;

/// Shows the line between all spines that "Increase contrast" of macOS asks for, or takes it away.
- (void)markEdge;

/// Fits the last picture into the current size until a new one is painted, for resizing the window.
- (void)stretch;

/// Shows what was painted.
- (void)settle;

/**
 Takes over a cover.

 @param cover  A `CGImageRef`.
 @param ground The color of the book as `0xRRGGBB`.
 @param ink    The color of the lettering as `0xRRGGBB`.
 */
- (void)setCover:(id)cover ground:(uint32_t)ground ink:(uint32_t)ink;

/**
 Puts the controls back and shows the spine at the height the book returned with.

 @param growth How much higher the book is than at rest, `1` for not at all.
 */
- (void)returnWithGrowth:(CGFloat)growth;

/**
 Hands over everything that is seen of the book, for carrying it. Its place stays, empty and without a shadow.

 @return The layer, as large as the spine, for the layer it is carried in.
 */
- (CALayer *)handOver;

/// Shows the book in its place again after it was carried.
- (void)takeBack;

/// Whether the book is in somebody's hand.
@property (nonatomic, readonly, getter=isCarried) BOOL carried;

/// The loudness of the sound for the bars, used only for the podcast that is listened to.
- (void)showLevels:(NSArray<NSNumber *> *)bands;

@end

NS_ASSUME_NONNULL_END
