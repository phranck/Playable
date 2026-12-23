#import "LWBroadcastReporter.h"
#import "LWCatalogNotifications.h"
#import "LWChannel+Convenience.h"
#import "LWChannelManager.h"
#import "Macros.h"

/// An app with an old catalog can take a later change for the start. A report this recent already covers it.
static const NSTimeInterval LWBroadcastRepeatInterval = 120;
/// Length CloudKit delivers unshortened in a push.
static const NSUInteger LWBroadcastTextLimit = 100;
/// Large enough for the opened notification. The catalog itself only needs smaller ones.
static NSString *const LWBroadcastCoverField = @"coverartThumbnail800";

@interface LWBroadcastReporter ()
@property (nonatomic, strong) LWChannelManager *catalog;
@property (nonatomic, strong) id<LWBroadcastStoring> store;
@property (nonatomic, copy) NSString *server;
@end

@implementation LWBroadcastReporter

- (instancetype)initWithCatalog:(LWChannelManager *)catalog store:(id<LWBroadcastStoring>)store server:(NSString *)server {
    self = [super init];
    if (!self) return nil;
    _catalog = catalog;
    _store = store;
    _server = [server copy];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(stateReported:)
                                               name:LWPushNotificationChannelStateUpdated object:nil];
    return self;
}

/**
 Accepts only a change this app saw happen. A state found by loading the catalog has no time of change.
 @param note Names the registration, its new state and the time of the change.
 */
- (void)stateReported:(NSNotification *)note {
    NSString *channelId = note.userInfo[kUserInfoChannelIdKey];
    NSString *name = note.userInfo[kUserInfoChannelStateKey];
    NSString *changed = note.userInfo[kUserInfoChangeDateKey];
    if (![channelId isKindOfClass:NSString.class] || ![name isKindOfClass:NSString.class] || !changed) return;
    LWChannelState state = [LWChannel channelStateForStateString:name];
    if (state != LWChannelStateLive && state != LWChannelStatePreshow) return;
    NSISO8601DateFormatter *formatter = NSISO8601DateFormatter.new;
    formatter.formatOptions |= NSISO8601DateFormatWithFractionalSeconds;
    NSDate *date = [formatter dateFromString:changed];
    if (!date) return;
    [self.catalog loadChannelWithId:channelId completion:^(LWChannel *channel) {
        if (!channel) return;
        CKRecord *record = [self recordForChannel:channel stateName:name changed:changed date:date];
        [self createRecord:record channelId:channelId state:state];
    }];
}

/**
 Describes a broadcast.
 @param channel Registration that went on air.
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
    record[LWBroadcastNameKey] = podcast.name ?: @"";
    record[LWBroadcastDateKey] = date;
    record[LWBroadcastCollapseKey] = [@[podcastId, name] componentsJoinedByString:@"."];
    PFFileObject *file = podcast.leader.parseObject[LWBroadcastCoverField];
    NSString *cover = ([file isKindOfClass:PFFileObject.class] ? file.url : nil) ?: podcast.coverartThumbnail200URL.absoluteString;
    if (cover.length && cover.length <= 2 * LWBroadcastTextLimit) {
        NSUInteger half = MIN(cover.length, LWBroadcastTextLimit);
        record[LWBroadcastCoverStartKey] = [cover substringToIndex:half];
        record[LWBroadcastCoverEndKey] = [cover substringFromIndex:half];
    }
    return record;
}

/**
 Saves a report unless another app was faster.
 @param record Description of the broadcast.
 @param channelId Registration that went on air.
 @param state Preshow or live.
 */
- (void)createRecord:(CKRecord *)record channelId:(NSString *)channelId state:(LWChannelState)state {
    NSDate *earliest = [(NSDate *)record[LWBroadcastDateKey] dateByAddingTimeInterval:-LWBroadcastRepeatInterval];
    NSPredicate *recent = [NSPredicate predicateWithFormat:@"%K == %@ AND %K == %@ AND %K == %@ AND %K > %@",
                           LWBroadcastServerKey, record[LWBroadcastServerKey], LWBroadcastPodcastKey, record[LWBroadcastPodcastKey],
                           LWBroadcastStateKey, record[LWBroadcastStateKey], LWBroadcastDateKey, earliest];
    [self.store findBroadcast:recent completion:^(BOOL found, NSError *searchError) {
        if (found) return;
        /// The identifier still prevents a second report of the same change.
        if (searchError) LWLogError(@"could not look for a broadcast: %@", searchError.localizedDescription);
        [self.store createRecord:record completion:^(NSError *error) {
            if (!error) {
                LWLog(@"reported a broadcast of %@", channelId);
                if (self.didReport) self.didReport(channelId, state);
            } else if (error.code != CKErrorServerRecordChanged || ![error.domain isEqualToString:CKErrorDomain]) {
                LWLogError(@"could not report a broadcast: %@", error.localizedDescription);
            }
        }];
    }];
}
@end
