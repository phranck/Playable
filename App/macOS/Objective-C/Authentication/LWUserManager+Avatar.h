#import <AppKit/AppKit.h>
#import "LWUserManager.h"

typedef void (^LWAvatarImageHandler)(NSImage *fetchedImage);

@interface LWUserManager (Avatar)
/// Loads a Gravatar at the size of the placeholder, which stays visible until the image arrives.
- (void)avatarImageForUser:(PFUser *)inUser withPlaceholderImage:(NSImage *)placeholderImage completion:(LWAvatarImageHandler)completion;
@end
