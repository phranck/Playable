//
//  LWEpisodeText.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

@class LWEpisodeLink;

NS_ASSUME_NONNULL_BEGIN

/**
 The description of an episode as plain text with links.

 A link is an area of its own, so the keyboard and VoiceOver reach it. Only `http` and `https` ever become one.
 */
@interface LWEpisodeText : NSView

/// Called for a link. Without it the browser opens it.
@property (nonatomic, copy, nullable) void (^openLink)(NSURL *address);

/**
 Shows a text.

 Where the text of a link is found in it, that part is the link. The others follow below. Addresses that stand in the
 text itself become links too.

 @param text  The text.
 @param links Its links in their order.
 */
- (void)showText:(NSString *)text links:(NSArray<LWEpisodeLink *> *)links;

/**
 Breaks the lines for a width.

 @param width The width in points.
 @return The height the text needs, or 0 without any.
 */
- (CGFloat)heightForWidth:(CGFloat)width;

@end

NS_ASSUME_NONNULL_END
