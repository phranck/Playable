#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/**
 Lets the system wake the closed app now and then to correct the number on its icon, in case a push was lost.
 The system decides when, and never wakes an app the listener has swiped away. Main thread only.
 */
@interface LWBadgeRefresh : NSObject
/**
 Accepts wake-ups. The system requires this before launch finishes.
 @param work Corrects the number and calls its completion once with whether that worked.
 */
+ (void)registerWork:(void (^)(void (^completion)(BOOL success)))work;
/**
 Requests the next wake-up or withdraws it.
 @param wanted Whether the listener allows the number. A new request replaces the pending one.
 */
+ (void)setWanted:(BOOL)wanted;
@end
NS_ASSUME_NONNULL_END
