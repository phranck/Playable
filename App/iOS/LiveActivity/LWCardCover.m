#import "LWCardCover.h"
#import <MediaPlayer/MPMediaItem.h>
#import <UIKit/UIKit.h>

/// Largest cover, 56 points in the expanded Dynamic Island at three pixels each.
static const CGFloat LWCardCoverPixels = 168;
/// JPEG quality from 0 to 1 with hardly visible losses.
static const CGFloat LWCardCoverQuality = 0.85;

@implementation LWCardCover {
    /// Absent without an App Group.
    NSURL *_directory;
    /// Cover from which the file was made.
    MPMediaItemArtwork *_artwork;
}

- (instancetype)initWithDirectory:(NSURL *)directory {
    self = [super init];
    if (!self) return nil;
    _directory = directory;
    return self;
}

- (void)useArtwork:(MPMediaItemArtwork *)artwork {
    if (_artwork == artwork) return;
    _artwork = artwork;
    _name = nil;
    if (!_directory) return;
    [NSFileManager.defaultManager removeItemAtURL:_directory error:NULL];
    UIImage *image = [artwork imageWithSize:artwork.bounds.size];
    if (image.size.width && image.size.height) [self writeImage:[self squareOfImage:image]];
}

/**
 Fills a square with the shorter side of the cover.
 @param image Cover of any positive size.
 */
- (UIImage *)squareOfImage:(UIImage *)image {
    UIGraphicsImageRendererFormat *format = UIGraphicsImageRendererFormat.preferredFormat;
    format.scale = 1;
    CGSize size = CGSizeMake(LWCardCoverPixels, LWCardCoverPixels);
    CGFloat scale = LWCardCoverPixels / MIN(image.size.width, image.size.height);
    CGFloat width = image.size.width * scale, height = image.size.height * scale;
    CGRect frame = CGRectMake((size.width - width) / 2, (size.height - height) / 2, width, height);
    return [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format] imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [image drawInRect:frame];
    }];
}

/**
 Saves the file under a new name, which makes the extension read it. It must stay readable while the iPhone is locked.
 @param image Square cover.
 */
- (void)writeImage:(UIImage *)image {
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"];
    NSData *data = UIImageJPEGRepresentation(image, LWCardCoverQuality);
    [NSFileManager.defaultManager createDirectoryAtURL:_directory withIntermediateDirectories:YES attributes:nil error:NULL];
    if ([data writeToURL:[_directory URLByAppendingPathComponent:name]
                 options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:NULL]) _name = name;
}

@end
