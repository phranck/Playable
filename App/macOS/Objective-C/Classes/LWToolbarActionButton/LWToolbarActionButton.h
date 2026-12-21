#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Native button interaction with a shared matte circle or capsule instead of a glass bezel.
@interface LWToolbarActionButton : NSButton
/// Subclasses can become input surfaces while retaining the same resting appearance.
@property (nonatomic, readonly) BOOL showsInteractionFeedback;
@end

NS_ASSUME_NONNULL_END
