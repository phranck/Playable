//
//  LWSpineView.h
//  A fixed spine on the left of the shelf together with the sheet behind it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <AppKit/AppKit.h>
#import "LWShelfHotspot.h"
#import "LWShelfState.h"
#import "LWShortcutRoom.h"

NS_ASSUME_NONNULL_BEGIN

/// The distance of the row of badges on the fixed spines from the lower edge of the window, in points.
FOUNDATION_EXPORT const CGFloat LWSpineBadgeFoot;

/// The distance from the upper edge of a sheet to the room below its heading, in points.
FOUNDATION_EXPORT const CGFloat LWSpineSheetTop;

/// The margin of a sheet on every side, in points.
FOUNDATION_EXPORT const CGFloat LWSpineSheetMargin;

/// What a content adopts to bring a heading of its own. The sheet then paints none.
@protocol LWSpineSheetContent <NSObject>

/// Stands inside the content and gets the focus after the sheet opened.
@property (nonatomic, readonly) NSView *heading;

@optional
/// Gets the focus in place of the heading after a book led back to the content, or `nil`.
@property (nonatomic, readonly, nullable) NSView *placeOfReturn;

@end

/**
 Shows the name of a page from top to bottom. An open one has its sheet to the right of it.

 The sheet gets its whole width at once. The neighbors lie above it and uncover it by gliding aside.
 */
@interface LWSpineView : NSView <LWShortcutRoom>

/**
 A closed spine.

 @param page The page it stands for.
 @return The spine without a size.
 */
- (instancetype)initWithPage:(LWShelfPage)page NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// The page it stands for.
@property (nonatomic, readonly) LWShelfPage page;

/// Called when the listener opens or closes a page here. The spine of today also has buttons for the settings and the search.
@property (nonatomic, copy, nullable) void (^toggle)(LWShelfPage page);

/// The areas that can be operated, from top to bottom. The first one is the spine itself.
@property (nonatomic, copy, readonly) NSArray<LWShelfHotspot *> *hotspots;

/// Shows the line between all spines that "Increase contrast" of macOS asks for, or takes it away.
- (void)markEdge;

/// The heading of the open sheet, which is where VoiceOver goes after opening.
@property (nonatomic, readonly, nullable) NSView *heading;

/**
 Brings in the sheet.

 @param content Fills the whole sheet above the heading, or `nil` for a sheet with nothing but its heading.
 @param width   The width of the sheet in points.
 @param isAnimated Whether the contents fade in.
 */
- (void)openSheetWithContent:(nullable NSView *)content width:(CGFloat)width animated:(BOOL)isAnimated;

/**
 Fades the contents out. The empty sheet stays until `-removeSheet`, because the neighbors still have to cover it.

 @param isAnimated Whether it takes time.
 */
- (void)closeSheetAnimated:(BOOL)isAnimated;

/// Takes a closed sheet away after the neighbors have covered it.
- (void)removeSheet;

/// Whether a closed sheet waits as it is for `-reopenSheetAnimated:`, outside of the window. Without that nothing of it stays in memory.
@property (nonatomic) BOOL keepsSheet;

/**
 Brings a kept sheet back as it was left. In the middle of its way out it goes on from what is seen.

 @param isAnimated Whether the contents fade in.
 @return `NO` where no sheet is kept.
 */
- (BOOL)reopenSheetAnimated:(BOOL)isAnimated;

/// What fills the open sheet, or `nil`.
@property (nonatomic, readonly, nullable) NSView *content;

/// What gets the focus after `-reopenSheetAnimated:`.
@property (nonatomic, readonly, nullable) NSView *placeOfReturn;

@end

NS_ASSUME_NONNULL_END
