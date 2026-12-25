//
//  LWShelfGrid.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfScrollView.h"

NS_ASSUME_NONNULL_BEGIN

/**
 Shows any number of things in equal cells and keeps cells only for what is in sight.

 A thing keeps its cell when the others change, so the keyboard focus and the pointer follow it to its new place. A
 subclass says what a thing is and how a cell shows it.

 One row above and below what is seen has cells as well. Whilst somebody scrolls, the row ahead fills step by step, and
 as soon as they pause both rows are whole.
 */
@interface LWShelfGrid : LWShelfScrollView

/**
 An empty grid.

 @param columns The number of cells side by side, at least one. A single column is as wide as the grid allows.
 @param size    The size of a cell in points. The next row begins right below it.
 @param gap     The room between two columns in points.
 @param insets  The room around all cells in points.
 @param make    Creates a cell.
 @return The grid.
 */
- (instancetype)initWithColumns:(NSUInteger)columns cellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets cell:(NSView *(^)(void))make NS_DESIGNATED_INITIALIZER;

/**
 An empty grid whose cells fill the width: as many columns as fit, all of the same width.

 @param size   The smallest size of a cell in points. A wider one is as much higher.
 @param gap    The smallest room between two columns in points.
 @param insets The room around all cells in points.
 @param make   Creates a cell.
 @return The grid.
 */
- (instancetype)initWithLeastCellSize:(NSSize)size gap:(CGFloat)gap insets:(NSEdgeInsets)insets cell:(NSView *(^)(void))make;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// What is shown, in its order. Setting it leaves the place where it was scrolled to.
@property (nonatomic, copy) NSArray *items;

/// Shows every cell in use once more.
- (void)refresh;

/**
 The place of a thing in the document.

 @param index Its position in `items`.
 @return Its frame in points.
 */
- (NSRect)frameOf:(NSUInteger)index;

/**
 The first thing of the uppermost row of which at least half is seen, or the one last scrolled to as long as nobody has scrolled since.
 `NSNotFound` without any.
 */
@property (nonatomic, readonly) NSUInteger topIndex;

/**
 Scrolls until the row of a thing is the uppermost one, or as far as there is something below it.

 @param index Its position in `items`.
 */
- (void)scrollToIndex:(NSUInteger)index;

/**
 Does the same, but goes only so far that another thing is in sight as well.

 @param index The position of the thing that is to be at the top.
 @param other The position of the one that has to be in sight.
 */
- (void)scrollToIndex:(NSUInteger)index showing:(NSUInteger)other;

/// Puts a certain place of the document to the upper edge. It stops at both ends.
- (void)showFrom:(CGFloat)top;

/// The cell that has the keyboard focus, or that contains what has it.
@property (nonatomic, readonly, nullable) __kindof NSView *focusedCell;

/**
 The cell of a thing, also of one out of sight. Such a cell stays only if it gets the keyboard focus at once.

 @param index Its position in `items`.
 */
- (__kindof NSView *)cellAtIndex:(NSUInteger)index;

// MARK: - For a subclass

/// What tells one thing from another, also after it was loaded anew.
- (id<NSCopying>)keyOfItem:(id)item;

/// Lets a cell show a thing.
- (void)showItem:(id)item in:(__kindof NSView *)cell;

/// What takes the keyboard focus in a cell, the cell itself by default. `nil` where it takes none.
- (nullable NSView *)focusTargetOf:(__kindof NSView *)cell;

@end

NS_ASSUME_NONNULL_END
