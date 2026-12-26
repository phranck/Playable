//
//  LWShelfCatalog.h
//  Connects the shelf with the catalog, the listener and the player.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfSource.h"

@class LWChannelManager, LWCoverPalette, LWPlayer, LWPodcastLibrary, LWUserManager;

NS_ASSUME_NONNULL_BEGIN

/**
 Turns the catalog into podcasts of the shelf and passes every request on.

 The identifier of a podcast is the `channelId` the catalog shows it under. A podcast without a live registration is
 followed by its feed and has its permanent ID instead. Whoever has both is there once, as the live podcast.
 Pinned podcasts are kept on this Mac.
 Main thread only.
 */
@interface LWShelfCatalog : NSObject <LWShelfSource>

/**
 Starts following every change.

 @param catalog  Supplies the podcasts and their broadcasts.
 @param users    Owner of the listener and the subscriptions.
 @param player   Plays the live broadcasts.
 @param library  Supplies the podcasts followed by their feeds, and learns which live ones the listener follows.
 @param palette  Learns which book each live podcast has, so its colors match the book.
 @param defaults Keeps the pinned podcasts.
 @return The source for a shelf, with everything already known.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog
                          users:(LWUserManager *)users
                         player:(LWPlayer *)player
                        library:(LWPodcastLibrary *)library
                        palette:(LWCoverPalette *)palette
                       defaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Notices from now on when this Mac loses its connection or gets it back.
- (void)watchConnection;

/**
 Takes over the state of the connection. A returned one loads everything that was missed.

 @param isConnected Whether this Mac reaches any network.
 */
- (void)connectionDidChange:(BOOL)isConnected;

@end

NS_ASSUME_NONNULL_END
