//
//  LWWebAddress.h
//  Which addresses out of a feed Playable follows.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import <sys/socket.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Reads an address somebody else has written.

 @param text The text, possibly absent and possibly relative.
 @param base What a relative address belongs to, or `nil`.
 @return An absolute `http` or `https` address with a host, or `nil` for everything else.
 */
FOUNDATION_EXPORT NSURL *_Nullable LWWebAddress(NSString *_Nullable text, NSURL *_Nullable base);

/**
 Tells whether a host belongs to this device or its local network by its name or its number alone.

 @param host The host of an address, a name or a number in any notation.
 @return `YES` for one that nothing from outside may lead to.
 */
FOUNDATION_EXPORT BOOL LWIsLocalHost(NSString *_Nullable host);

/**
 Tells whether a resolved address belongs to this device or its local network.

 @param address The address as the system resolved it. Another family than IPv4 and IPv6 counts as local.
 @return `YES` for one that nothing from outside may lead to.
 */
FOUNDATION_EXPORT BOOL LWIsLocalAddress(const struct sockaddr *address);

NS_ASSUME_NONNULL_END
