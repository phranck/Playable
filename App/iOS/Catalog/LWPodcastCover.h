#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN
@class LWChannel;

/// Square artwork with a state capsule and an optional outer favorite mark. Only the image clips.
@interface LWPodcastCover : UIView

/**
 Binds the artwork and both marks to a single current identity.
 @param channel Podcast to display or `nil` on reuse.
 @param favorite Whether the current listener follows this podcast, false by default.
 */
- (void)showChannel:(nullable LWChannel *)channel favorite:(BOOL)favorite;

/// Spoken description of visible marks, empty for an unmarked podcast.
@property (nonatomic, readonly) NSString *marks;

@end
NS_ASSUME_NONNULL_END
