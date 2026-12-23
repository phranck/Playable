#import <CloudKit/CloudKit.h>
#import "LWChannel.h"

NS_ASSUME_NONNULL_BEGIN

/// Record type of the start of a broadcast. A record is never changed after its creation.
FOUNDATION_EXPORT NSString *const LWBroadcastRecordType;
/// Server the broadcast belongs to, so that test data never reaches a listener.
FOUNDATION_EXPORT NSString *const LWBroadcastServerKey;
/// Registration a follow is stored under. All registrations of one podcast share it.
FOUNDATION_EXPORT NSString *const LWBroadcastPodcastKey;
/// Registration that went on air.
FOUNDATION_EXPORT NSString *const LWBroadcastChannelKey;
/// Name of the state, `preshow` or `live`.
FOUNDATION_EXPORT NSString *const LWBroadcastStateKey;
/// Title for the text of the notification.
FOUNDATION_EXPORT NSString *const LWBroadcastNameKey;
/// First and second half of the cover's address. CloudKit may shorten a text above 100 characters in a push.
FOUNDATION_EXPORT NSString *const LWBroadcastCoverStartKey;
FOUNDATION_EXPORT NSString *const LWBroadcastCoverEndKey;
/// Time of the change on the server.
FOUNDATION_EXPORT NSString *const LWBroadcastDateKey;
/// Podcast and state. A push replaces an earlier one with the same value.
FOUNDATION_EXPORT NSString *const LWBroadcastCollapseKey;

/// The requests to iCloud, so that tests never reach it. Every completion arrives on the main queue.
@protocol LWBroadcastStoring <NSObject>
/**
 Looks for matching broadcasts.
 @param predicate Condition on the fields above.
 @param completion Receives whether one exists. An error leaves the answer open.
 */
- (void)findBroadcast:(NSPredicate *)predicate completion:(void (^)(BOOL found, NSError *_Nullable error))completion;
/**
 Creates a record.
 @param record New record. An identifier that is already taken fails with `CKErrorServerRecordChanged`.
 @param completion Receives the error or `nil`.
 */
- (void)createRecord:(CKRecord *)record completion:(void (^)(NSError *_Nullable error))completion;
/**
 Reads the listener's subscriptions, which all devices with the same iCloud account share.
 @param completion Receives their identifiers, or the error.
 */
- (void)loadSubscriptions:(void (^)(NSSet<NSString *> *_Nullable identifiers, NSError *_Nullable error))completion;
/**
 Changes the listener's subscriptions in one request.
 @param subscriptions Subscriptions to add.
 @param identifiers Subscriptions to end.
 @param completion Receives the error or `nil`.
 */
- (void)saveSubscriptions:(NSArray<CKSubscription *> *)subscriptions deleteSubscriptions:(NSArray<NSString *> *)identifiers
               completion:(void (^)(NSError *_Nullable error))completion;
@end

/// The public database Podlive and Playable share. Creating it without the iCloud entitlement raises an exception.
@interface LWBroadcastCloud : NSObject <LWBroadcastStoring>
/// Value of `LWBroadcastServerKey` for the server this build talks to.
@property (class, nonatomic, readonly) NSString *server;
@end

NS_ASSUME_NONNULL_END
