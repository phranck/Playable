#import "LWUserManager+Avatar.h"
#import "NSString+Tools.h"
#import "LWImageCache.h"

@implementation LWUserManager (Avatar)

// Gravatar keys avatars by the SHA256 of the lowercased email.
- (void)avatarImageForUser:(PFUser *)inUser withPlaceholderImage:(NSImage *)placeholderImage completion:(LWAvatarImageHandler)completion {
    if (!inUser.email || !completion) return;

    let imageURLString = [NSString stringWithFormat:@"https://www.gravatar.com/avatar/%@?s=96&d=404", inUser.email.lowercaseString.sha256HEX];
    LWAvatarImageHandler showImage = ^(NSImage *image) {
        image.size = placeholderImage.size;
        completion(image);
    };
    [NSImage loadFromURL:[NSURL URLWithString:imageURLString]
        placeholderImage:placeholderImage
         prefetchHandler:showImage
         fetchCompletion:^(NSImage *image, BOOL isCached) {
             showImage(image);
         }];
}

@end
