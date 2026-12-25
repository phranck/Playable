//
//  LWMarkedLabel.h
//  A line in which found letters are marked.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A line that lays a yellow ground below the letters somebody searched for. Use it like any other label of the shelf.
@interface LWMarkedLabel : NSTextField

/// Which letters are marked. An empty range, as at first, marks none.
@property (nonatomic) NSRange markedRange;

@end

NS_ASSUME_NONNULL_END
