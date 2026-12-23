//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShareLink.h"
#import "LWCatalogNotifications.h"
#import "LWChannel.h"
#import "Macros.h"

// The site whose links Playable writes and opens, and the path below which they carry an identifier.
// The first host is the one a link is minted with; the rest are accepted when one arrives.
static NSString *const kShareLinkHosts[] = { @"playable.at", @"www.playable.at" };
static NSString *const kShareLinkChannelPathComponent = @"live";

// The longest identifier accepted from a link. Parse object identifiers are ten characters, so this
// is not a description of the format. It stops an arbitrarily long string reaching a lookup.
static const NSUInteger kShareLinkMaximumChannelIdLength = 64;


@implementation LWShareLink

+ (NSURL *)urlForChannel:(LWChannel *)channel {
    let channelId = channel.channelId;
    if (channelId.length == 0) return nil;

    // Built through the components rather than by joining text, so an identifier that should never
    // need escaping is escaped anyway if one ever does.
    let components = NSURLComponents.new;
    components.scheme = @"https";
    components.host = kShareLinkHosts[0];
    components.path = [NSString stringWithFormat:@"/%@/%@", kShareLinkChannelPathComponent, channelId];

    return components.URL;
}

+ (NSString *)channelIdFromURL:(NSURL *)url {
    if (!url) return nil;

    if (![url.scheme isEqualToString:@"https"]) return nil;

    var hostIsOurs = NO;
    for (NSUInteger index = 0; index < sizeof(kShareLinkHosts) / sizeof(kShareLinkHosts[0]); index++) {
        if ([url.host caseInsensitiveCompare:kShareLinkHosts[index]] == NSOrderedSame) {
            hostIsOurs = YES;
            break;
        }
    }
    if (!hostIsOurs) return nil;

    // pathComponents leads with "/" for an absolute path, so a channel link has exactly three.
    let components = url.pathComponents;
    if (components.count != 3) return nil;
    if (![components[1] isEqualToString:kShareLinkChannelPathComponent]) return nil;

    return [self validatedChannelId:components[2]];
}

+ (NSString *)channelIdFromNotificationUserInfo:(NSDictionary *)userInfo {
    NSDictionary *payload = userInfo[kRemoteNotificationPayloadKey];
    if (![payload isKindOfClass:NSDictionary.class]) return nil;

    return [self validatedChannelId:payload[kUserInfoChannelIdKey]];
}

// Links and notifications both arrive from outside, so neither reaches a lookup without this.
+ (NSString *)validatedChannelId:(NSString *)channelId {
    if (![channelId isKindOfClass:NSString.class]) return nil;
    if (channelId.length == 0 || channelId.length > kShareLinkMaximumChannelIdLength) return nil;

    NSMutableCharacterSet *const allowed = [NSCharacterSet.alphanumericCharacterSet mutableCopy];
    [allowed addCharactersInString:@"_-"];
    if ([channelId rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound) return nil;

    // An identifier starts with a letter or a digit, so a leading hyphen cannot arrive as one.
    if (![NSCharacterSet.alphanumericCharacterSet characterIsMember:[channelId characterAtIndex:0]]) return nil;

    return channelId;
}

@end
