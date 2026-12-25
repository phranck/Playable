#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN
@class MPMediaItemArtwork;

/// Makes the image file that the card shares with the extension. Main thread only.
@interface LWCardCover : NSObject
/**
 Leaves the folder alone until the first call of `useArtwork:`.
 @param directory Folder used for this file alone, or `nil` without an App Group. There is no file then.
 */
- (instancetype)initWithDirectory:(nullable NSURL *)directory;
- (instancetype)init NS_UNAVAILABLE;
/**
 Replaces the previous file. The same cover is prepared only once.
 @param artwork Current cover, or `nil` to remove the file.
 */
- (void)useArtwork:(nullable MPMediaItemArtwork *)artwork;
/// File name inside the folder, `nil` without a cover or App Group.
@property (nonatomic, copy, readonly, nullable) NSString *name;
@end

NS_ASSUME_NONNULL_END
