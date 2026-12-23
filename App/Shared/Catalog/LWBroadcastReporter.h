#import "LWBroadcastCloud.h"

NS_ASSUME_NONNULL_BEGIN
@class LWChannelManager;

/**
 Reports the start and the end of a broadcast to iCloud. Apple notifies everybody who follows the podcast of the
 start, and both tell a closed app to count the broadcasts again.

 Every running app sees the same change. All of them derive the same identifier from it, so iCloud keeps only the
 first report. Main thread only.
 */
@interface LWBroadcastReporter : NSObject
/**
 Observes the catalog's state reports.
 @param catalog Supplies the podcast's registrations.
 @param store Receives the reports.
 @param server Server the catalog belongs to.
 @param defaults Remembers the reports to remove later.
 */
- (instancetype)initWithCatalog:(LWChannelManager *)catalog store:(id<LWBroadcastStoring>)store server:(NSString *)server
                       defaults:(NSUserDefaults *)defaults;
- (instancetype)init NS_UNAVAILABLE;
/// Called after this device has reported a start. iCloud sends no push for it to the same device.
@property (nonatomic, copy, nullable) void (^didReport)(NSString *channelId, LWChannelState state);
@end
NS_ASSUME_NONNULL_END
