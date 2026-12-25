#import "LWBroadcastReporter.h"
#import "LWCatalogNotifications.h"
#import "LWChannel+Convenience.h"
#import "LWChannelManager.h"
#import "Macros.h"

/// An app with an old catalog can take a later change for the start. A report this recent already covers it.
static const NSTimeInterval LWBroadcastRepeatInterval = 120;
/// Nobody needs a report after this time. Only the app that created one may remove it.
static const NSTimeInterval LWBroadcastLifetime = 24 * 60 * 60;
/// Reports of this app that still exist, with the time of the change.
static NSString *const LWBroadcastOwnReportsKey = @"BroadcastReports";

@interface LWBroadcastReporter ()
@property (nonatomic, strong) LWChannelManager *catalog;
@property (nonatomic, strong) id<LWBroadcastStoring> store;
@property (nonatomic, copy) NSString *server;
@property (nonatomic, strong) NSUserDefaults *defaults;
@end

@implementation LWBroadcastReporter

- (instancetype)initWithCatalog:(LWChannelManager *)catalog store:(id<LWBroadcastStoring>)store server:(NSString *)server
                       defaults:(NSUserDefaults *)defaults {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _store = store;
    _server = [server copy];
    _defaults = defaults;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stateReported:)
                                               name:LWPushNotificationChannelStateUpdated object:nil];
    return self;
}

/**
 Accepts only a change this app saw happen. A state found by loading the catalog has no time of change.
 A podcast that is still on air under another registration has not ended.
 @param note Names the registration, its new state and the time of the change.
 */
- (void)stateReported:(NSNotification *)note {
    NSString *channelId = note.userInfo[kUserInfoChannelIdKey];
    NSString *name = note.userInfo[kUserInfoChannelStateKey];
    NSString *changed = note.userInfo[kUserInfoChangeDateKey];
    if (![channelId isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class] || !changed) return;
    LWChannelState state = [LWChannel channelStateForStateString:name];
    BOOL ended = [note.userInfo[kUserInfoBroadcastEndedKey] boolValue];
    if (state != LWChannelStateLive && state != LWChannelStatePreshow && !ended) return;
    NSISO8601DateFormatter *formatter = NSISO8601DateFormatter.new;
    formatter.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date = [formatter dateFromString:changed];
    if (!date) return;
    [self.catalog loadChannelWithId:channelId completion:^(LWChannel *channel) {
        if (!channel || (ended && [self isOnAirBesides:channel])) return;
        CKRecord *record = [self recordForChannel:channel stateName:name changed:changed date:date];
        [self createRecord:record channelId:channelId state:state];
    }];
}

/**
 Looks for a broadcast of the same podcast.
 @param channel Registration that went off air. The Mac still holds its earlier state.
 @returns Whether another registration of its podcast is on air.
 */
- (BOOL)isOnAirBesides:(LWChannel *)channel {
    for (LWChannel *member in [self.catalog podcastWithId:channel.channelId].members) {
        if (![member.channelId isEqualToString:channel.channelId] && LWChannelStateIsOnAir(member.state)) return YES;
    }
    return NO;
}

/**
 Describes a broadcast.
 @param channel Registration that went on or off air.
 @param name Name of its new state.
 @param changed Time of the change exactly as the server sent it, which is the same text for every app.
 @param date The same time.
 @returns A record that is not saved yet.
 */
- (CKRecord *)recordForChannel:(LWChannel *)channel stateName:(NSString *)name changed:(NSString *)changed date:(NSDate *)date {
    LWChannel *podcast = [self.catalog podcastWithId:channel.channelId] ?: channel;
    NSString *podcastId = podcast.leader.channelId;
    NSString *identifier = [@[self.server, channel.channelId, name, changed] componentsJoinedByString:@"."];
    CKRecord *record = [[CKRecord alloc] initWithRecordType:LWBroadcastRecordType
                                                   recordID:[[CKRecordID alloc] initWithRecordName:identifier]];
    record[LWBroadcastServerKey] = self.server;
    record[LWBroadcastPodcastKey] = podcastId;
    record[LWBroadcastChannelKey] = channel.channelId;
    record[LWBroadcastStateKey] = name;
    record[LWBroadcastDateKey] = date;
    record[LWBroadcastCollapseKey] = [@[podcastId, name] componentsJoinedByString:@"."];
    return record;
}

/**
 Saves a report unless another app was faster.
 @param record Description of the broadcast.
 @param channelId Registration that went on or off air.
 @param state Its new state. Only the start of a broadcast is passed to `didReport`.
 */
- (void)createRecord:(CKRecord *)record channelId:(NSString *)channelId state:(LWChannelState)state {
    NSDate *date = record[LWBroadcastDateKey];
    NSDate *earliest = [date dateByAddingTimeInterval:-LWBroadcastRepeatInterval];
    /// A false report dated in the future would otherwise hold back all real ones.
    NSDate *latest = [date dateByAddingTimeInterval:LWBroadcastRepeatInterval];
    NSPredicate *recent = [NSPredicate predicateWithFormat:@"%K == %@ AND %K == %@ AND %K == %@ AND %K > %@ AND %K < %@",
                           LWBroadcastServerKey, record[LWBroadcastServerKey], LWBroadcastPodcastKey, record[LWBroadcastPodcastKey],
                           LWBroadcastStateKey, record[LWBroadcastStateKey], LWBroadcastDateKey, earliest,
                           LWBroadcastDateKey, latest];
    [self.store findBroadcast:recent completion:^(BOOL found, NSError *searchError) {
        if (found) return;
        /// The identifier still prevents a second report of the same change.
        if (searchError) LWLogError(@"could not look for a broadcast: %@", searchError.localizedDescription);
        NSDictionary<NSString *, NSDate *> *reports = [self.defaults dictionaryForKey:LWBroadcastOwnReportsKey] ?: @{};
        NSArray<NSString *> *obsolete = [reports keysOfEntriesPassingTest:^BOOL(NSString *name, NSDate *created, BOOL *stop) {
            return [date timeIntervalSinceDate:created] > LWBroadcastLifetime;
        }].allObjects;
        [self.store createRecord:record deleteRecords:obsolete completion:^(NSError *error) {
            if (!error) {
                NSMutableDictionary *remaining = [[self.defaults dictionaryForKey:LWBroadcastOwnReportsKey] ?: @{} mutableCopy];
                [remaining removeObjectsForKeys:obsolete];
                remaining[record.recordID.recordName] = date;
                [self.defaults setObject:remaining forKey:LWBroadcastOwnReportsKey];
                LWLog(@"reported a broadcast of %@", channelId);
                if (self.didReport && LWChannelStateIsOnAir(state)) self.didReport(channelId, state);
            } else if (error.code != CKErrorServerRecordChanged || ![error.domain isEqualToString:CKErrorDomain]) {
                LWLogError(@"could not report a broadcast: %@", error.localizedDescription);
            }
        }];
    }];
}
@end
