//
//  LWShelfMenu.h
//  What a right click on a book offers.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfSource.h"

NS_ASSUME_NONNULL_BEGIN

/// The menu of one podcast. It offers only what is possible right now.
@interface LWShelfMenu : NSMenu

/**
 Creates the menu for the current state of a podcast.

 @param podcast The podcast.
 @param source  Carries out what is chosen.
 @return The menu.
 */
+ (instancetype)menuForPodcast:(LWShelfPodcast *)podcast source:(id<LWShelfSource>)source;

@end

NS_ASSUME_NONNULL_END
