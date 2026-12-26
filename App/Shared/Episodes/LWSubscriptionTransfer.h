//
//  LWSubscriptionTransfer.h
//  Takes subscriptions from one podcast app to another.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

@class LWChannelManager, LWPodcastLibrary, LWUserManager;

NS_ASSUME_NONNULL_BEGIN

/// Posted on the main thread when an import begins, gets on or ends, with the transfer as the object.
FOUNDATION_EXPORT NSNotificationName const LWSubscriptionTransferDidChangeNotification;

/// What an import has brought.
@interface LWTransferResult : NSObject
/// How many podcasts are followed now and were not before, and how many were already.
@property (nonatomic, readonly) NSUInteger added, known;
/// The names of those that could not be followed.
@property (nonatomic, copy, readonly) NSArray<NSString *> *refused;
/// Whether it was called off before its end. What was followed until then stays.
@property (nonatomic, readonly, getter=isCancelled) BOOL cancelled;
/// Why the file as a whole was of no use, in `LWFeedErrorDomain` or the one of the file system, or `nil`.
@property (nonatomic, strong, readonly, nullable) NSError *error;
@end

/**
 Reads and writes all subscriptions as an OPML file. Used on the main thread.

 A podcast with live broadcasts is followed through the Podlive account, so it is known on every device. All others are
 followed by their feeds. Only the address of the feed tells which is which, never a name or a website. An import goes on whatever is on the screen, until it is done or called off.
 */
@interface LWSubscriptionTransfer : NSObject

/**
 @param library Follows podcasts by their feeds.
 @param catalog Knows the podcasts with live broadcasts.
 @param users   Knows the listener.
 @return The transfer.
 */
- (instancetype)initWithLibrary:(LWPodcastLibrary *)library catalog:(LWChannelManager *)catalog users:(LWUserManager *)users NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

/// Whether an import is on its way.
@property (nonatomic, readonly, getter=isImporting) BOOL importing;
/// How many podcasts of the file are done, and how many there are. Both are 0 until the file was read.
@property (nonatomic, readonly) NSUInteger done, total;
/// What the last import has brought, or `nil` before its end and once it was read.
@property (nonatomic, strong, readonly, nullable) LWTransferResult *result;

/// Follows every podcast in a file. Does nothing whilst another import is on its way.
/// @param file An OPML file.
- (void)importFile:(NSURL *)file;

/// Calls the import off.
- (void)cancel;

/// The listener has read the result.
- (void)forgetResult;

/// Whether every subscription is known by now. Before that an exported file would lack some of them.
@property (nonatomic, readonly, getter=isReady) BOOL ready;

/// @return All subscriptions as an OPML file, sorted by their names, or `nil` without any and before `ready`.
- (nullable NSData *)exportedFile;

@end

NS_ASSUME_NONNULL_END
