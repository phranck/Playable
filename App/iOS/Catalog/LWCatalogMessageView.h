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
    LWCatalogMessageNoLive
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

@end
NS_ASSUME_NONNULL_END
