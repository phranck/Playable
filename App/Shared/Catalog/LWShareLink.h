//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

@class LWChannel;

NS_ASSUME_NONNULL_BEGIN

/**
 The addresses the site playable.at and the app share for one podcast.

 Both halves live here. Playable mints a link when somebody shares a podcast, and reads one when macOS
 hands a link over, and a host named in one place and validated in another would drift the moment
 either changed.

 The rules are written down once, in the Playable repository under `packages/contracts`, because the
 site mints these links too. What is repeated here is the identifier form and nothing else.

 Two link shapes exist. `/live/<id>` carries a channel identifier, and it is the one Playable both
 writes and acts on. The readable `/<podcast-name>` form carries a name that only playable.at can
 turn back into an identifier, so Playable never writes one and declines one that arrives.
 */
@interface LWShareLink : NSObject

/**
 The address that opens this podcast, in Playable where it is installed and in a browser otherwise.

 @param channel The podcast being shared.
 @return The link, or nil for a channel carrying no identifier.
 */
+ (nullable NSURL *)urlForChannel:(nullable LWChannel *)channel;

/**
 The channel identifier inside a link, or nil for anything else.

 Nil covers a readable link, a deeper path, a foreign host, a plain HTTP address and an identifier
 carrying a character no identifier has. A link that is not understood is left to the browser.

 @param url The address macOS handed over.
 @return The identifier, ready to be looked up.
 */
+ (nullable NSString *)channelIdFromURL:(nullable NSURL *)url;

/**
 The channel identifier inside a notification, held to the same rules as one inside a link.

 @param userInfo The notification's content, shaped like the backend's own.
 @return The identifier, or nil for a missing or malformed one.
 */
+ (nullable NSString *)channelIdFromNotificationUserInfo:(nullable NSDictionary *)userInfo;

@end

NS_ASSUME_NONNULL_END
