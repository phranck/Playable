#import "LWCardCover.h"
#import <MediaPlayer/MPMediaItem.h>

/// Largest cover on a card, 132 points at three pixels each.
static const CGFloat LWCardCoverPixels = 396;
/// Hardly visible losses at about 40 KB per cover.
static const CGFloat LWCardCoverQuality = 0.85;

@implementation LWCardCover {
    /// Absent without an App Group.
    NSURL *_directory;
    /// Cover from which the image and the file were made.
    MPMediaItemArtwork *_artwork;
}

- (instancetype)initWithDirectory:(NSURL *)directory {
    self = [super init];
    if (!self) return nil;
    _directory = directory;
    return self;
}

- (BOOL)useArtwork:(MPMediaItemArtwork *)artwork {
    if (_artwork == artwork) return NO;
    _artwork = artwork;
    _image = nil;
    _name = nil;
    if (_directory) [NSFileManager.defaultManager removeItemAtURL:_directory error:NULL];
    UIImage *image = [artwork imageWithSize:artwork.bounds.size];
    if (!image.size.width || !image.size.height) return YES;
    _image = [self squareOfImage:image];
    if (_directory) [self writeImage];
    return YES;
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

/// A new name makes the extension read the new file. It must stay readable while the iPhone is locked.
- (void)writeImage {
    NSString *name = [NSUUID.UUID.UUIDString stringByAppendingPathExtension:@"jpg"];
    NSData *data = UIImageJPEGRepresentation(_image, LWCardCoverQuality);
    [NSFileManager.defaultManager createDirectoryAtURL:_directory withIntermediateDirectories:YES attributes:nil error:NULL];
    if ([data writeToURL:[_directory URLByAppendingPathComponent:name]
                 options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:NULL]) _name = name;
}

@end
