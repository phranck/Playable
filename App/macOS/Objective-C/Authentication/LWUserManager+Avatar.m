#import "LWUserManager+Avatar.h"
#import "PFUser+Playable.h"
#import "LWImageCache.h"

@implementation LWUserManager (Avatar)

- (void)avatarImageForUser:(PFUser *)inUser withPlaceholderImage:(NSImage *)placeholderImage completion:(LWAvatarImageHandler)completion {
    let imageURL = [inUser avatarURLWithPixels:96];
    if (!imageURL || !completion) return;

    LWAvatarImageHandler showImage = ^(NSImage *image) {
        image.size = placeholderImage.size;
        completion(image);
    };
    [NSImage loadFromURL:imageURL
        placeholderImage:placeholderImage
         prefetchHandler:showImage
         fetchCompletion:^(NSImage *image, BOOL isCached) {
             showImage(image);
         }];
}

@end
