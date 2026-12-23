#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class MPMediaItemArtwork;

/// Makes the image file that one kind of card shares with the extension. Main thread only.
@interface LWCardCover : NSObject
/**
 Leaves the folder alone until the first call of `useArtwork:`.
 @param directory Folder used by this kind of card alone, or `nil` without an App Group. There is no file then.
 */
- (instancetype)initWithDirectory:(nullable NSURL *)directory;
- (instancetype)init NS_UNAVAILABLE;
/**
 Replaces the previous file. The same cover is prepared only once.
 @param artwork Current cover, or `nil` to remove the file.
 @returns `YES` if the cover changed.
 */
- (BOOL)useArtwork:(nullable MPMediaItemArtwork *)artwork;
/// Square image, `nil` without a cover.
@property (nonatomic, strong, readonly, nullable) UIImage *image;
/// File name inside the folder, `nil` without a cover or App Group.
@property (nonatomic, copy, readonly, nullable) NSString *name;
@end

NS_ASSUME_NONNULL_END
