//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAirPlayReceiver.h"
#import "AirplayKit.h"

/// Each app keeps an `AirPlay` table in the languages it speaks.
#define LWAirPlayReceiverText(key, comment) NSLocalizedStringFromTableInBundle(key, @"AirPlay", [NSBundle bundleForClass:LWAirPlayReceiver.class], comment)

@implementation LWAirPlayReceiver

- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                              host:(NSString *)host
                              port:(uint16_t)port
                             model:(NSString *)model
                      manufacturer:(NSString *)manufacturer {
    return [self initWithIdentifier:identifier name:name host:host port:port model:model
                      manufacturer:manufacturer fullyDescribed:YES];
}

- (instancetype)initWithIdentifier:(NSString *)identifier
                              name:(NSString *)name
                              host:(NSString *)host
                              port:(uint16_t)port
                             model:(NSString *)model
                      manufacturer:(NSString *)manufacturer
                    fullyDescribed:(BOOL)fullyDescribed {
    self = [super init];
    if (!self) return nil;

    _identifier = [identifier copy];
    _name = [name copy];
    _host = [host copy];
    _port = port;
    _model = [model copy];
    _manufacturer = [manufacturer copy];
    _fullyDescribed = fullyDescribed;

    return self;
}

// MARK: - Failures

// Only Apple's own devices leave the manufacturer empty. Mac models read `Mac16,11`, `MacBookPro18,1`
// or `iMac21,1`.
- (LWAirPlayAccessControl)accessControl {
    if (self.manufacturer.length > 0) return LWAirPlayAccessControlUnknown;
    if ([self.model containsString:@"Mac"]) return LWAirPlayAccessControlMac;
    if ([self.model hasPrefix:@"AudioAccessory"] || [self.model hasPrefix:@"AppleTV"]) return LWAirPlayAccessControlHome;
    return LWAirPlayAccessControlUnknown;
}

- (NSString *)refusalMessage {
    switch (self.accessControl) {
        case LWAirPlayAccessControlMac: {
            NSBundle *app = NSBundle.mainBundle;
            NSString *name = [app objectForInfoDictionaryKey:@"CFBundleDisplayName"] ?: [app objectForInfoDictionaryKey:@"CFBundleName"];
            return [NSString localizedStringWithFormat:LWAirPlayReceiverText(@"%1$@ doesn’t let %2$@ connect. On that Mac, open System Settings > General > AirDrop & Continuity. Under “AirPlay Receiver”, allow AirPlay for “Anyone on the Same Network” and turn off the password.", @"A Mac refused. Speaker, then this app. Menu names match macOS"), self.name, name ?: NSProcessInfo.processInfo.processName];
        }
        case LWAirPlayAccessControlHome:
            return [NSString localizedStringWithFormat:LWAirPlayReceiverText(@"%@ only accepts certain people or asks for a code. You can change this in the Home app.", @"A HomePod or Apple TV refused"), self.name];
        case LWAirPlayAccessControlUnknown:
            return [NSString localizedStringWithFormat:LWAirPlayReceiverText(@"%@ refused the connection. It may need a password or accept only certain devices.", @"A speaker answered and refused"), self.name];
    }
}

- (NSString *)connectionFailureMessage {
    return [NSString localizedStringWithFormat:LWAirPlayReceiverText(@"Could not connect to %@.", @"A speaker could not be reached"), self.name];
}

- (NSString *)removalFailureMessage {
    return [NSString localizedStringWithFormat:LWAirPlayReceiverText(@"%@ could not be disconnected.", @"A speaker stays in the group"), self.name];
}

// MARK: - Appearance

- (NSString *)symbolName {
    return [self.class symbolNameForManufacturer:self.manufacturer model:self.model];
}

- (NSString *)productName {
    return [self.class productNameForManufacturer:self.manufacturer model:self.model];
}

- (NSString *)productNameFromResolvedNames:(NSDictionary<NSString *, NSString *> *)productNames {
    NSString *resolved = productNames[self.identifier];
    return resolved.length > 0 ? resolved : self.productName;
}

+ (NSString *)symbolNameForManufacturer:(NSString *)manufacturer model:(NSString *)model {
    char name[64];
    pa_symbol_name(manufacturer.UTF8String, model.UTF8String, name, sizeof(name));
    return @(name);
}

+ (NSString *)productNameForManufacturer:(NSString *)manufacturer model:(NSString *)model {
    char product[PA_MAX_NAME];
    pa_product_name(manufacturer.UTF8String, model.UTF8String, product, sizeof(product));
    NSString *name = @(product);
    return name.length > 0 ? name : nil;
}

// MARK: - NSObject

// Two sightings of the same speaker are the same receiver, which is what lets the popover keep its
// selection whilst the list underneath is replaced wholesale on every change.
- (BOOL)isEqual:(id)object {
    if (self == object) return YES;
    if (![object isKindOfClass:LWAirPlayReceiver.class]) return NO;

    return [self.identifier isEqualToString:((LWAirPlayReceiver *)object).identifier];
}

- (NSUInteger)hash {
    return self.identifier.hash;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %@ at %@:%u, a %@>",
            NSStringFromClass(self.class), self.name, self.host, self.port, (self.model.length > 0 ? self.model : @"receiver of no stated model")];
}

// MARK: - NSCopying

// Immutable, so a copy is the receiver itself.
- (id)copyWithZone:(nullable NSZone *)zone {
    return self;
}

@end
