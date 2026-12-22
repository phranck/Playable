#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Replacement content for a grid with no rows. A failed refresh of an existing grid uses a separate banner.
typedef NS_ENUM(NSInteger, LWCatalogMessage) {
    /// A first result is pending. This is the initial state.
    LWCatalogMessageLoading,
    /// The first attempt failed and can be retried.
    LWCatalogMessageUnavailable,
    /// A successful response contained no enabled podcasts.
    LWCatalogMessageEmpty,
    /// The live segment is empty while the complete catalog remains accessible.
    LWCatalogMessageNoLive,
    /// The listener has no favorites in the loaded catalog.
    LWCatalogMessageNoFavorites,
    /// Clearing the search restores the full catalog.
    LWCatalogMessageNoResults
};

/// Scrolls only when the current Dynamic Type size or orientation requires it.
@interface LWCatalogMessageView : UIScrollView

/**
 Installs a single message and its applicable recovery control.
 @param message Reason the grid has no rows.
 @param target Controller handling the recovery action, unused during loading.
 @param action Selector for switching segments or retrying the request.
 @returns A centered, accessible status view.
 */
- (instancetype)initWithMessage:(LWCatalogMessage)message target:(id)target action:(SEL)action;

/**
 Builds the inline recovery control shared by existing catalog content and details.
 @param target Receiver for the retry action.
 @param action A selector with no arguments.
 @returns A wrapping button that announces the error and action together.
 */
+ (UIButton *)retryButtonWithTarget:(id)target action:(SEL)action;

/// Returns the same localized save failure for any surface offering a retry.
+ (NSString *)favoriteFailure;

@end
NS_ASSUME_NONNULL_END
