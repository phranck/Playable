//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// What keeps a sender out when a receiver refuses to pair. Each kind has its own setting.
typedef NS_ENUM(NSInteger, LWAirPlayAccessControl) {
    /// Not an Apple device, or it did not say what it is.
    LWAirPlayAccessControlUnknown,
    /// A Mac, whose AirPlay Receiver starts out open to its own Apple Account only.
    LWAirPlayAccessControlMac,
    /// A HomePod or an Apple TV, whose access is set in the Home app.
    LWAirPlayAccessControlHome
};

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

/// Where its owner decides who may play to it.
@property (nonatomic, readonly) LWAirPlayAccessControl accessControl;

/// Says why it refused this app, as far as its kind tells, and where its owner can change that.
@property (nonatomic, readonly) NSString *refusalMessage;

/// Says that connecting failed for any reason other than a refusal.
@property (nonatomic, readonly) NSString *connectionFailureMessage;

/// Says that it stayed in the group although it was deselected.
@property (nonatomic, readonly) NSString *removalFailureMessage;

/// The SF Symbol that draws it, such as `homepod.mini.fill`.
@property (nonatomic, readonly) NSString *symbolName;

/// What its service record says it is, such as "Sonos One". `nil` where it said nothing.
@property (nonatomic, readonly, nullable) NSString *productName;

/**
 What to show under its name: the resolved description where there is one, otherwise `productName`.
 @param productNames The browser's resolved descriptions, keyed by receiver identifier.
 */
- (nullable NSString *)productNameFromResolvedNames:(nullable NSDictionary<NSString *, NSString *> *)productNames;

/**
 The symbol for a device that is not a receiver, such as the Mac this runs on.
 @param manufacturer Empty for Apple's own devices.
 @param model Model identifier, such as `Mac16,11`.
 */
+ (NSString *)symbolNameForManufacturer:(NSString *)manufacturer model:(NSString *)model;
/// The product name for the same two fields, or `nil` where they say nothing.
+ (nullable NSString *)productNameForManufacturer:(NSString *)manufacturer model:(NSString *)model;

@end

NS_ASSUME_NONNULL_END
