#import "LWArtworkLoader+NowPlaying.h"
#import "LWChannelManager.h"
#import "LWLivePlayer+NowPlaying.h"
#import "LWPlaybackSession_Private.h"
#import "LWPodcastPresentation.h"

/// A detached channel allows catalog fields to change in place without Parse.
@interface LWNowPlayingChannel : LWChannel
/// A unique identity prevents unrelated notifications from matching this fixture.
@property (nonatomic, copy) NSString *identifier;
/// The title can become blank at the next publication.
@property (nonatomic, copy) NSString *titleText;
/// Absent when the podcast has no creator.
@property (nonatomic, copy) NSString *artistText;
/// The initial direct address may become invalid while paused.
@property (nonatomic, copy) NSURL *address;
/// The original can change during an outstanding request.
@property (nonatomic, copy) NSURL *original;
/// Optional fallback, absent by default.
@property (nonatomic, copy) NSURL *thumbnail;
/// The broadcast is live by default.
@property (nonatomic) LWChannelState phase;
/// Current audience, zero by default.
@property (nonatomic) NSInteger audience;
/**
 Builds a live broadcast with distinct optional metadata and no backend object.
 @returns A playable channel whose original cover has a unique address.
 */
+ (instancetype)broadcast;
@end

/// Initialize only the local collections of a detached manager.
@interface LWChannelManager (NowPlayingFixture)
/// Returns an independent manager without starting a query or a listener.
- (instancetype)initSingleton;
@end

/// Only this catalog's player receives its successful publications.
@interface LWNowPlayingCatalog : LWChannelManager
/// The two fixture channels until an offline test removes one.
@property (nonatomic, copy) NSArray<LWChannel *> *channels;
/// Advances the actual player's artwork revision and revalidates the selection.
- (void)publish;
@end

/// No player node or URL task is created. The test drives the inherited status callback.
@interface LWNowPlayingStream : LWAudioStream
/// Starts at zero and must reach one only once per connection.
@property (nonatomic) NSUInteger starts;
/// Pause, Stop and replacement must release the attempt.
@property (nonatomic) BOOL closed;
@end

/// Exercise real session transitions with an in-memory stream for every attempt.
@interface LWNowPlayingPlayer : LWLivePlayer
/// Initially zero. A repeated Play must not allocate a new decoder.
@property (nonatomic) NSUInteger attempts;
/// Retained after closure to allow a late status report.
@property (nonatomic, strong) LWNowPlayingStream *latest;
@end

/// Retain delivery after cancellation to model an already queued callback.
@interface LWDeferredCover : LWArtworkRequest
/// Original or fallback address supplied by the observer.
@property (nonatomic, copy) NSURL *source;
/// An image resolves the request. A missing image reports failure.
@property (nonatomic, copy) void (^reply)(UIImage *image);
/// False until the observer detaches this subscription.
@property (nonatomic) BOOL canceled;
@end

/// A private cache and explicit completions replace every production transfer.
@interface LWNowPlayingLoader : LWArtworkLoader
/// Retain all attempts, including canceled requests, in delivery-independent order.
@property (nonatomic, strong) NSMutableArray<LWDeferredCover *> *requests;
/// Only listed URLs have a catalog image to borrow. Initially empty.
@property (nonatomic, copy) NSDictionary<NSURL *, UIImage *> *previews;
/// A known failure completes inline, before the loader returns its cancellation token.
@property (nonatomic, copy) NSURL *failedSource;
@end

/**
 Draw a local bitmap whose point size identifies the source.
 @param edge Positive width and height in points.
 @returns An in-memory image with no asset or file dependency.
 */
UIImage *LWTestCover(CGFloat edge);
