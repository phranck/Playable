#import "LWBroadcastCloud.h"
#import "LWBackendSwitch.h"

/// Shared by both apps. A container can never be deleted or renamed.
static NSString *const LWBroadcastContainer = @"iCloud.work.layered.playable";

NSString *const LWBroadcastRecordType = @"Broadcast";
NSString *const LWBroadcastServerKey = @"server";
NSString *const LWBroadcastPodcastKey = @"podcastId";
NSString *const LWBroadcastChannelKey = @"channelId";
NSString *const LWBroadcastStateKey = @"state";
NSString *const LWBroadcastDateKey = @"startedAt";
NSString *const LWBroadcastCollapseKey = @"collapseId";

@interface LWBroadcastCloud ()
@property (nonatomic, strong) CKDatabase *database;
@end

@implementation LWBroadcastCloud

+ (NSString *)server {
    return LWBackendSwitch.isStaging ? @"staging" : @"production";
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _database = [CKContainer containerWithIdentifier:LWBroadcastContainer].publicCloudDatabase;
    return self;
}

/**
 Starts a request the system does not postpone.
 @param operation Configured operation.
 */
- (void)start:(CKDatabaseOperation *)operation {
    operation.qualityOfService = NSQualityOfServiceUserInitiated;
    [self.database addOperation:operation];
}

- (void)findBroadcast:(NSPredicate *)predicate completion:(void (^)(BOOL, NSError *))completion {
    CKQuery *query = [[CKQuery alloc] initWithRecordType:LWBroadcastRecordType predicate:predicate];
    CKQueryOperation *operation = [[CKQueryOperation alloc] initWithQuery:query];
    operation.resultsLimit = 1;
    operation.desiredKeys = @[];
    __block BOOL found = NO;
    operation.recordMatchedBlock = ^(CKRecordID *identifier, CKRecord *record, NSError *error) { found = YES; };
    operation.queryCompletionBlock = ^(CKQueryCursor *cursor, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(found, error); });
    };
    [self start:operation];
}

- (void)createRecord:(CKRecord *)record deleteRecords:(NSArray<NSString *> *)names completion:(void (^)(NSError *))completion {
    NSMutableArray<CKRecordID *> *obsolete = NSMutableArray.new;
    for (NSString *name in names) [obsolete addObject:[[CKRecordID alloc] initWithRecordName:name]];
    CKModifyRecordsOperation *operation = [[CKModifyRecordsOperation alloc] initWithRecordsToSave:@[record] recordIDsToDelete:obsolete];
    operation.savePolicy = CKRecordSaveIfServerRecordUnchanged;
    __block BOOL created = NO;
    __block NSError *failure;
    operation.perRecordSaveBlock = ^(CKRecordID *identifier, CKRecord *saved, NSError *error) {
        created = !error;
        failure = error;
    };
    operation.modifyRecordsCompletionBlock = ^(NSArray *saved, NSArray *deleted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(created ? nil : failure ?: error); });
    };
    [self start:operation];
}

- (void)loadSubscriptions:(void (^)(NSSet<NSString *> *, NSError *))completion {
    CKFetchSubscriptionsOperation *operation = CKFetchSubscriptionsOperation.fetchAllSubscriptionsOperation;
    operation.fetchSubscriptionCompletionBlock = ^(NSDictionary<CKSubscriptionID, CKSubscription *> *subscriptions, NSError *error) {
        NSSet *identifiers = error ? nil : [NSSet setWithArray:subscriptions.allKeys ?: @[]];
        dispatch_async(dispatch_get_main_queue(), ^{ completion(identifiers, error); });
    };
    [self start:operation];
}

- (void)saveSubscriptions:(NSArray<CKSubscription *> *)subscriptions deleteSubscriptions:(NSArray<NSString *> *)identifiers
               completion:(void (^)(NSError *))completion {
    CKModifySubscriptionsOperation *operation = [[CKModifySubscriptionsOperation alloc] initWithSubscriptionsToSave:subscriptions
                                                                                         subscriptionIDsToDelete:identifiers];
    operation.modifySubscriptionsCompletionBlock = ^(NSArray *saved, NSArray *deleted, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ completion(error); });
    };
    [self start:operation];
}
@end
