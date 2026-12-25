//
//  LWPodcastID.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <CommonCrypto/CommonDigest.h>
#import "LWPodcastID.h"

/// A longer one is no ID but an accident.
static const NSUInteger kLongestGuid = 200;

static NSString *Trimmed(NSString *text) { return [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]; }

NSString *LWFeedKey(NSString *feed) {
    NSString *key = Trimmed(feed);
    NSRange scheme = [key rangeOfString:@"^[^:/?#]*://" options:NSRegularExpressionSearch];
    if (scheme.length) key = [key substringFromIndex:NSMaxRange(scheme)];
    while ([key hasSuffix:@"/"]) key = [key substringToIndex:key.length - 1];
    return key.length ? key : nil;
}

NSString *LWPodcastID(NSString *guid, NSString *feed) {
    NSString *own = Trimmed(guid).lowercaseString;
    if (own.length && own.length <= kLongestGuid) return own;

    NSData *key = [LWFeedKey(feed) dataUsingEncoding:NSUTF8StringEncoding];
    if (!key) return nil;

    // The namespace for podcasts. The Mac also has this rule in C for the books, which the iPhone does not carry.
    uuid_t space;
    [[[NSUUID alloc] initWithUUIDString:@"ead4c236-bf58-58c6-a2c6-a6b28d128cb6"] getUUIDBytes:space];
    NSMutableData *message = [NSMutableData dataWithBytes:space length:sizeof space];
    [message appendData:key];
    uint8_t digest[CC_SHA1_DIGEST_LENGTH];
    CC_SHA1(message.bytes, (CC_LONG)message.length, digest);
    digest[6] = (digest[6] & 0x0F) | 0x50;
    digest[8] = (digest[8] & 0x3F) | 0x80;
    return [[NSUUID alloc] initWithUUIDBytes:digest].UUIDString.lowercaseString;
}
