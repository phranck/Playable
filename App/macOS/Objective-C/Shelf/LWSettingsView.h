//
//  LWSettingsView.h
//  The sections of the settings as spines.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWSettingsPage.h"
#import "LWShelfHotspot.h"
#import "LWShortcutRoom.h"

NS_ASSUME_NONNULL_BEGIN

/// The width of a closed section in points.
FOUNDATION_EXPORT const CGFloat LWSettingsSpineWidth;

/// One spine of the settings and what stands behind it.
@interface LWSettingsSection : NSObject

/**
 A section.

 @param name     Its name, which is also its heading.
 @param color    The ground of its spine.
 @param ink      The lettering on the spine.
 @param makePage Creates what stands in it. It is called each time the section opens.
 @return The section.
 */
- (instancetype)initWithName:(NSString *)name
                       color:(NSColor *)color
                         ink:(NSColor *)ink
                    makePage:(NSView<LWSettingsContent> *(^)(void))makePage NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, copy, readonly) NSString *name;
@property (nonatomic, readonly) NSColor *color, *ink;
@property (nonatomic, copy, readonly) NSView<LWSettingsContent> *(^makePage)(void);

/// Whether its page is dark in both appearances. `NO` by default.
@property (nonatomic) BOOL alwaysDark;

@end

/**
 The sections of the settings side by side, exactly one of which is open.

 They follow the motion of the shelf: every section gets its size at once and glides to its place, and the right
 neighbor covers what closes.
 */
@interface LWSettingsView : NSView

/**
 The settings with one open section.

 @param sections From left to right.
 @param index    The section that is open.
 @return The view without a size.
 */
- (instancetype)initWithSections:(NSArray<LWSettingsSection *> *)sections openIndex:(NSUInteger)index NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The index of the open section.
@property (nonatomic, readonly) NSUInteger openIndex;

/// Called after another section opened.
@property (nonatomic, copy, nullable) void (^didOpen)(NSUInteger index);

/// What stands in the open section.
@property (nonatomic, readonly) NSView<LWSettingsContent> *page;

/// The spines from left to right. That of the open section is hidden.
@property (nonatomic, copy, readonly) NSArray<LWShelfHotspot *> *spines;

/// The same spines, telling where a badge has room.
@property (nonatomic, copy, readonly) NSArray<NSView<LWShortcutRoom> *> *rooms;

/// Whether nothing glides. Follows "Reduce motion" of macOS and can be set for tests.
@property (nonatomic) BOOL prefersNoMotion;

/**
 Opens a section and closes the other one.

 @param index The section.
 */
- (void)openSectionAtIndex:(NSUInteger)index;

@end

NS_ASSUME_NONNULL_END
