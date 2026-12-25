//
//  LWLibraryPodcast.h
//  A podcast whose feed this device reads.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One podcast at one moment. Whoever receives it only reads it.
@interface LWLibraryPodcast : NSObject

/// The permanent ID. It changes at most once, when the feed turns out to name an ID of its own.
@property (nonatomic, copy) NSString *identifier;
/// The address the feed is read from.
@property (nonatomic, copy) NSURL *feed;
/// Never empty. Until the feed was read it is the name the podcast was added with, or the host of its feed.
@property (nonatomic, copy) NSString *name;
/// The description as plain text, or empty.
@property (nonatomic, copy) NSString *text;
/// Who makes the podcast, or empty.
@property (nonatomic, copy) NSString *creator;
@property (nonatomic, copy, nullable) NSString *language;
@property (nonatomic, copy, nullable) NSURL *website;
@property (nonatomic, copy, nullable) NSURL *cover;
/// Whether the owner does not want the podcast to be taken over by another platform.
@property (nonatomic, getter=isLocked) BOOL locked;
/// Whether the listener follows the podcast through its feed. Subscriptions of the Podlive account do not count here.
@property (nonatomic, getter=isSubscribed) BOOL subscribed;
/// When its latest episode was published, or `nil` without one.
@property (nonatomic, copy, nullable) NSDate *latest;
/// How often reading the feed has failed since the last success.
@property (nonatomic) NSInteger failures;

@end

NS_ASSUME_NONNULL_END
