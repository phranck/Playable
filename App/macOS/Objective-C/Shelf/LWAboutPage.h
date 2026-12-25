//
//  LWAboutPage.h
//  Playable about itself.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsPage.h"

NS_ASSUME_NONNULL_BEGIN

/// What stands below the name of the app.
typedef NS_ENUM(NSInteger, LWAboutPart) {
    LWAboutPartStory,
    LWAboutPartProjects,
    LWAboutPartThanks
};

/// The app, its version, how it came about, the other projects and whose work is in it. White on dark in both appearances.
@interface LWAboutPage : NSView <LWSettingsContent>

/// The part that can be read. The story at first.
@property (nonatomic) LWAboutPart part;

@end

NS_ASSUME_NONNULL_END
