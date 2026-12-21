//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

/// A row of bars showing how loud each band of what is playing is, from low on the left to high on the right.
@interface LWSpectrumView : NSView

/// One figure per bar, each from 0 to 1. Setting it draws; an empty array leaves the row at rest.
@property (nonatomic, copy) NSArray<NSNumber *> *bands;

/// What the bars are drawn in. The player hands this over, so the row belongs to the bar it sits in
/// rather than deciding a colour of its own. Nil leaves it in the colour text is drawn in.
@property (nullable, nonatomic, strong) NSColor *tintColor;

/// How the bands are drawn: standing on the floor of the row, or growing from a line through its
/// middle in both directions.
@property (nonatomic, assign) LWSpectrumStyle style;

/**
 Run when the row is clicked, which is what changes the style.

 Leave it nil and the row is decoration: a click goes to whatever lies under it, which is what the
 player bar wants everywhere but here.
 */
@property (nullable, nonatomic, copy) void (^clickHandler)(void);

/// How wide a single bar is drawn, in points. Nought lets each bar fill the room it is given, which is
/// what the player bar wants; a figure makes the row a comb of that thickness, spread over the width it
/// has.
@property (nonatomic, assign) CGFloat barWidth;

/**
 The same readings taken together into fewer of them.

 Where a row has no room for every band, neighbouring ones are grouped and the loudest of each group
 stands for it. The loudest rather than their average, because a beat standing in one band is exactly
 what the row is watched for and averaging is what would flatten it away.

 Here rather than inside the drawing, because the menu bar shows the same readings in five bars and has
 no view to ask.

 @param bands What was measured, from low to high.
 @param count How many are wanted. Nought, or more than there are, hands back what came in.
 @return One figure per bar, from low to high.
 */
+ (NSArray<NSNumber *> *)bands:(NSArray<NSNumber *> *)bands groupedInto:(NSUInteger)count;

@end

NS_ASSUME_NONNULL_END
