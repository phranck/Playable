#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Settings pushes this page to show the installed app, project links and Podlive story.
@interface LWAboutViewController : UITableViewController
/// Creates a fresh About page for the current settings stack.
- (instancetype)init;
/**
 Creates the same credits page for both entry points in Settings and About.
 @return A new list of library links with their original notices available offline.
 */
+ (UITableViewController *)acknowledgmentsViewController;
/// The installed primary icon, including the staging badge. `nil` in a bundle without an icon.
@property (class, nonatomic, readonly, nullable) UIImage *appIcon;
@end

NS_ASSUME_NONNULL_END
