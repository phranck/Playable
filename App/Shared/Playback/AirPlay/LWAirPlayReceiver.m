//
//  Created by Frank Gregor on 21.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWAirPlayReceiver.h"
#import "PlayableAirplay.h"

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

// MARK: - Access

// Only Apple's own devices leave the manufacturer empty. Mac models read `Mac16,11`, `MacBookPro18,1`
// or `iMac21,1`.
- (LWAirPlayAccessControl)accessControl {
    if (self.manufacturer.length > 0) return LWAirPlayAccessControlUnknown;
    if ([self.model containsString:@"Mac"]) return LWAirPlayAccessControlMac;
    if ([self.model hasPrefix:@"AudioAccessory"] || [self.model hasPrefix:@"AppleTV"]) return LWAirPlayAccessControlHome;
    return LWAirPlayAccessControlUnknown;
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
