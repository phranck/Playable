#import "LWBadgeRefresh.h"
#import <BackgroundTasks/BackgroundTasks.h>
#import "Macros.h"

/// Pushes do the regular work, so the system's budget is only used rarely.
static const NSTimeInterval LWBadgeRefreshInterval = 60 * 60;

@implementation LWBadgeRefresh

/// Entry of the same name in `Info.plist`, different for Playable and Playable Test.
+ (NSString *)identifier {
    return [NSBundle.mainBundle.bundleIdentifier stringByAppendingString:@".badge"];
}

+ (void)registerWork:(void (^)(void (^)(BOOL)))work {
    BOOL accepted = [BGTaskScheduler.sharedScheduler registerForTaskWithIdentifier:self.identifier usingQueue:dispatch_get_main_queue()
                                                                     launchHandler:^(BGTask *task) {
        /// One request leads to one wake-up, so each of them asks for the next.
        [self setWanted:YES];
        __block BOOL finished = NO;
        void (^finish)(BOOL) = ^(BOOL success) {
            if (finished) return;
            finished = YES;
            [task setTaskCompletedWithSuccess:success];
        };
        task.expirationHandler = ^{ dispatch_async(dispatch_get_main_queue(), ^{ finish(NO); }); };
        work(finish);
    }];
    if (!accepted) LWLogError(@"could not register the refresh of the badge");
}

+ (void)setWanted:(BOOL)wanted {
    if (!wanted) {
        [BGTaskScheduler.sharedScheduler cancelTaskRequestWithIdentifier:self.identifier];
        return;
    }
    BGAppRefreshTaskRequest *request = [[BGAppRefreshTaskRequest alloc] initWithIdentifier:self.identifier];
    request.earliestBeginDate = [NSDate dateWithTimeIntervalSinceNow:LWBadgeRefreshInterval];
    NSError *error;
    if (![BGTaskScheduler.sharedScheduler submitTaskRequest:request error:&error]) {
        LWLogError(@"could not request a refresh of the badge: %@", error.localizedDescription);
    }
}
@end
