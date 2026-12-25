//
//  LWWebAddress.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <arpa/inet.h>
#import <netinet/in.h>
#import "LWWebAddress.h"

static const NSUInteger kLongestAddress = 4096;

NSURL *LWWebAddress(NSString *text, NSURL *base) {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!trimmed.length || trimmed.length > kLongestAddress) return nil;

    NSURL *address = [NSURL URLWithString:trimmed relativeToURL:base].absoluteURL;
    NSString *scheme = address.scheme.lowercaseString;
    BOOL isWeb = [scheme isEqualToString:@"http"] || [scheme isEqualToString:@"https"];
    return isWeb && address.host.length ? address : nil;
}

/// Ranges of IPv4 that no public server has: the first address and the number of leading bits it shares with the rest.
static const struct { uint32_t first; int bits; } kLocalRanges[] = {
    {0x00000000, 8}, {0x0A000000, 8}, {0x64400000, 10}, {0x7F000000, 8}, {0xA9FE0000, 16}, {0xAC100000, 12},
    {0xC0000000, 24}, {0xC0A80000, 16}, {0xE0000000, 4}, {0xF0000000, 4}
};

/// @param address An IPv4 address in the byte order of this device.
static BOOL IsLocalNumber(uint32_t address) {
    for (size_t i = 0; i < sizeof kLocalRanges / sizeof *kLocalRanges; i++) {
        if ((address ^ kLocalRanges[i].first) >> (32 - kLocalRanges[i].bits) == 0) return YES;
    }
    return NO;
}

static uint32_t NumberFrom(const uint8_t *bytes) {
    return (uint32_t)bytes[0] << 24 | (uint32_t)bytes[1] << 16 | (uint32_t)bytes[2] << 8 | (uint32_t)bytes[3];
}

static BOOL IsLocalLongNumber(const struct in6_addr *address) {
    const uint8_t *bytes = address->s6_addr;
    if (IN6_IS_ADDR_V4MAPPED(address)) return IsLocalNumber(NumberFrom(bytes + 12));
    // An IPv4 address can be carried inside the ranges of NAT64 and 6to4.
    static const uint8_t translated[12] = {0, 0x64, 0xFF, 0x9B};
    if (memcmp(bytes, translated, sizeof translated) == 0) return IsLocalNumber(NumberFrom(bytes + 12));
    if (bytes[0] == 0x20 && bytes[1] == 0x02) return IsLocalNumber(NumberFrom(bytes + 2));
    // Only 2000::/3 is handed out to public servers.
    return bytes[0] >> 5 != 1;
}

BOOL LWIsLocalAddress(const struct sockaddr *address) {
    if (address->sa_family == AF_INET) return IsLocalNumber(ntohl(((const struct sockaddr_in *)(const void *)address)->sin_addr.s_addr));
    if (address->sa_family == AF_INET6) return IsLocalLongNumber(&((const struct sockaddr_in6 *)(const void *)address)->sin6_addr);
    return YES;
}

BOOL LWIsLocalHost(NSString *host) {
    NSString *name = [host.lowercaseString stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"[]."]];
    // The zone of a local IPv6 address stands behind the percent sign.
    NSRange zone = [name rangeOfString:@"%"];
    if (zone.length) name = [name substringToIndex:zone.location];
    if (!name.length) return YES;

    struct in_addr number;
    // Unlike `inet_pton` this one also reads the short, octal and hexadecimal notations that a connection would accept.
    if (inet_aton(name.UTF8String, &number)) return IsLocalNumber(ntohl(number.s_addr));
    struct in6_addr longNumber;
    if (inet_pton(AF_INET6, name.UTF8String, &longNumber) == 1) return IsLocalLongNumber(&longNumber);

    if (![name containsString:@"."]) return YES;
    for (NSString *suffix in @[@".localhost", @".local", @".internal", @".lan", @".home.arpa"]) if ([name hasSuffix:suffix]) return YES;
    return NO;
}
