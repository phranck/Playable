//
//  Created by Frank Gregor on 22.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWReceiverPicture.h"
#import "LWAirPlayReceiver.h"

#import "NSImage+Podlive.h"

// Where a UPnP device serves the description of itself. Sonos is the one manufacturer here known to
// do it, and it answers on this port on every model. A speaker that does not simply refuses the
// connection, which costs the timeout below and nothing else.
static const NSUInteger kDescriptionPort = 1400;
static NSString *const kDescriptionPath = @"/xml/device_description.xml";

// Long enough for a speaker that is awake on the same network, short enough that a list does not sit
// waiting on a device that is never going to answer.
static const NSTimeInterval kDescriptionTimeout = 2.0;
static const NSTimeInterval kPictureTimeout = 3.0;

@implementation LWReceiverPicture

+ (void)pictureForReceiver:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSImage *))handler {
    let identifier = receiver.identifier;

    if ([self.receiversWithoutAPicture containsObject:identifier]) {
        handler(nil);
        return;
    }

    let known = [self.pictures objectForKey:identifier];
    if (known) {
        handler(known);
        return;
    }

    // The system's own answer, which costs no network and is the better picture where it exists.
    let fromTheSystem = [NSImage deviceImageForModelIdentifier:receiver.model];
    if (fromTheSystem) {
        [self.pictures setObject:fromTheSystem forKey:identifier];
        handler(fromTheSystem);
        return;
    }

    [self askTheDevice:receiver completionHandler:^(NSImage *picture) {
        if (picture) {
            [self.pictures setObject:picture forKey:identifier];
        }
        else {
            [self.receiversWithoutAPicture addObject:identifier];
        }

        handler(picture);
    }];
}

// MARK: - Asking the device

// Two requests: the description, which says where its picture is, and then the picture. Both are
// plain HTTP on the local network, which is what a UPnP device serves and all it serves.
+ (void)askTheDevice:(LWAirPlayReceiver *)receiver completionHandler:(void (^)(NSImage *_Nullable))handler {
    let base = [self addressOfDevice:receiver];
    let description = [NSURL URLWithString:kDescriptionPath relativeToURL:base];
    if (!description) {
        [self answer:nil with:handler];
        return;
    }

    let request = [NSURLRequest requestWithURL:description
                                   cachePolicy:NSURLRequestUseProtocolCachePolicy
                               timeoutInterval:kDescriptionTimeout];

    let task = [NSURLSession.sharedSession dataTaskWithRequest:request
                                             completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        let path = (data ? [self picturePathInDescription:data] : nil);
        if (!path) {
            [self answer:nil with:handler];
            return;
        }

        [self fetchPictureAt:path from:base completionHandler:handler];
    }];

    [task resume];
}

+ (void)fetchPictureAt:(NSString *)path from:(NSURL *)base completionHandler:(void (^)(NSImage *_Nullable))handler {
    let address = [NSURL URLWithString:path relativeToURL:base];
    if (!address) {
        [self answer:nil with:handler];
        return;
    }

    let request = [NSURLRequest requestWithURL:address
                                   cachePolicy:NSURLRequestUseProtocolCachePolicy
                               timeoutInterval:kPictureTimeout];

    let task = [NSURLSession.sharedSession dataTaskWithRequest:request
                                             completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        [self answer:(data ? [[NSImage alloc] initWithData:data] : nil) with:handler];
    }];

    [task resume];
}

/**
 The first picture a device description names.

 The elements are read by their local name rather than by their qualified one, because the
 description sits in the UPnP namespace and asking for `iconList` alone finds nothing there.
 */
+ (nullable NSString *)picturePathInDescription:(NSData *)data {
    NSError *error = nil;
    let document = [[NSXMLDocument alloc] initWithData:data options:0 error:&error];
    if (!document) {
        return nil;
    }

    let found = [document objectsForXQuery:@"//*:iconList/*:icon/*:url" error:&error];

    return ((NSXMLNode *)found.firstObject).stringValue;
}

// MARK: - Private

// The Bonjour host carries a trailing dot, which is correct in a DNS name and wrong in a URL.
+ (NSURL *)addressOfDevice:(LWAirPlayReceiver *)receiver {
    let host = [receiver.host hasSuffix:@"."] ? [receiver.host substringToIndex:receiver.host.length - 1]
                                              : receiver.host;

    return [NSURL URLWithString:[NSString stringWithFormat:@"http://%@:%lu", host, (unsigned long)kDescriptionPort]];
}

// Everything above answers from whichever thread the request finished on, and every caller is
// drawing a list.
+ (void)answer:(nullable NSImage *)picture with:(void (^)(NSImage *_Nullable))handler {
    dispatch_async(dispatch_get_main_queue(), ^{
        handler(picture);
    });
}

+ (NSCache<NSString *, NSImage *> *)pictures {
    static NSCache *pictures;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pictures = NSCache.new;
    });

    return pictures;
}

// Held apart from the cache above, because a cache may evict and this is the answer that costs a
// request to work out again.
+ (NSMutableSet<NSString *> *)receiversWithoutAPicture {
    static NSMutableSet *receivers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        receivers = NSMutableSet.new;
    });

    return receivers;
}

@end
