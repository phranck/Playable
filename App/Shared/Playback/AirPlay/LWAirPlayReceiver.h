//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One AirPlay speaker, as the browser found it on the network.
@interface LWAirPlayReceiver : NSObject <NSCopying>

- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                              host:(NSString *)host
                              port:(uint16_t)port
                             model:(NSString *)model
                      manufacturer:(NSString *)manufacturer;
- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                              host:(NSString *)host
                              port:(uint16_t)port
                             model:(NSString *)model
                      manufacturer:(NSString *)manufacturer
                    fullyDescribed:(BOOL)fullyDescribed NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Stays the same across sightings, so a receiver that went away and came back is recognised.
@property (nonatomic, readonly) NSString *identifier;

/// What its owner called it, such as "Esszimmer". This is what the popover shows.
@property (nonatomic, readonly) NSString *name;

/// Where to reach it, as a host name rather than an address, because addresses move.
@property (nonatomic, readonly) NSString *host;

/// Its RTSP port, which is 7000 on every receiver seen so far.
@property (nonatomic, readonly) uint16_t port;

/**
 What it says it is, or an empty string where it said nothing.

 Apple's receivers give the identifier their hardware is known by everywhere else, such as
 `AudioAccessory5,1` for a HomePod mini, and macOS keeps a picture of every model it knows under
 exactly that code. Everybody else gives whatever they like: Sonos announces product names such as
 `Arc` or `One`. So it is worth using where it is recognised and worth ignoring where it is not.
 */
@property (nonatomic, readonly) NSString *model;

/**
 Who built it, such as `Sonos`, or an empty string where it said nothing.

 The other half of a product name: with `model` it reads as "Sonos One". Empty for Apple's
 receivers, which publish no such field, and that absence is what tells the two cases apart without
 a table of identifiers.
 */
@property (nonatomic, readonly) NSString *manufacturer;

/// Whether the AirPlay service carrying the manufacturer has been resolved.
@property (nonatomic, readonly, getter=isFullyDescribed) BOOL fullyDescribed;

@end

NS_ASSUME_NONNULL_END
