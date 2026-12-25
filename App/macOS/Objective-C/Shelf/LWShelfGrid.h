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
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;

/// What is shown, in its order.
@property (nonatomic, copy) NSArray *items;

/// Shows every cell in use once more.
- (void)refresh;

/**
 The place of a thing in the document.

 @param index Its position in `items`.
 @return Its frame in points.
 */
- (NSRect)frameOf:(NSUInteger)index;

/// The position of the thing at the upper edge of what is seen, or `NSNotFound` without any.
@property (nonatomic, readonly) NSUInteger topIndex;

/**
 The cell of a thing.

 @param index Its position in `items`.
 @return The cell, or `nil` where it is out of sight.
 */
- (nullable __kindof NSView *)cellAt:(NSUInteger)index;

/// Puts a certain place of the document to the upper edge. It stops at both ends.
- (void)showFrom:(CGFloat)top;

// MARK: - For a subclass

/// What tells one thing from another, also after it was loaded anew.
- (id<NSCopying>)keyOfItem:(id)item;

/// Lets a cell show a thing.
- (void)showItem:(id)item in:(__kindof NSView *)cell;

/// What takes the keyboard focus in a cell, the cell itself by default. `nil` where it takes none.
- (nullable NSView *)focusTargetOf:(__kindof NSView *)cell;

@end

NS_ASSUME_NONNULL_END
