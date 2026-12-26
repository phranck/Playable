//
//  LWPlainText.h
//  Turns the HTML of a feed into text.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>
#import "LWEpisode.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Turns a description into text without any markup.

 Paragraphs and lists keep their lines. Scripts, styles, control characters and characters that turn the direction of
 the text disappear.

 @param html  A description with or without HTML, possibly absent.
 @param limit The most characters that are kept.
 @param links Receives every web link with its title in order, or `NULL`.
 @return The text, empty where nothing readable is left.
 */
FOUNDATION_EXPORT NSString *LWPlainText(NSString *_Nullable html, NSUInteger limit, NSArray<LWEpisodeLink *> *_Nullable *_Nullable links);

/**
 Turns a name into a single line.

 @param html  A title or a name, possibly absent.
 @return The name without markup and without line breaks, at most 500 characters.
 */
FOUNDATION_EXPORT NSString *LWPlainName(NSString *_Nullable html);

NS_ASSUME_NONNULL_END
