//
//  LWDotMatrix.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// The dot matrix: dots of 1.5 pt with gaps of 0.5 pt, characters of 5 x 7 dots. Its step is a whole number of pixels on every screen, so it
/// does not follow `LWDeviceScale`. A smaller display has fewer dots instead.
///
/// Other scripts and marks come from the fonts of the system, as wide as they need to be. Their dots differ in brightness,
/// which keeps even the many strokes of a Japanese character apart in nine rows.
///
/// A picture on the matrix is a bitmap with one pixel per dot. The layer enlarges it without smoothing and lays a lattice
/// over it that covers the gaps, so an update costs a few kilobytes and no drawing.
#import "LWDrawing.h"

NS_ASSUME_NONNULL_BEGIN

/// The corners of the glass of every display, the cover included. With the wall around it the outer corners measure 7.
static const CGFloat LWDisplayCorner = 6;

/// The distance from one dot to the next, and the size of a dot, in points.
static const CGFloat LWDotPitch = 2, LWDotSize = 1.5;
/// The glass between the edge of a display and its dots.
static const CGFloat LWDotPad = 5;
/// The columns from one character to the next, the rows of a character, and the rows of a line whose letters may reach below it.
enum { LWCellColumns = 6, LWGlyphRows = 7, LWLineRows = 9 };

/// The phosphor colors of a display.
typedef NS_ENUM(NSInteger, LWPhosphor) { LWPhosphorBlue, LWPhosphorWhite, LWPhosphorAmber };
/// The brightness steps of a phosphor color.
typedef NS_ENUM(NSInteger, LWTone) { LWToneGhost, LWToneDim, LWToneNormal, LWToneBright, LWTonePeak };

/// The lettering of a line: 5 x 7 dots, the large face of a name, and digits of seven segments, 14 dots tall.
typedef NS_ENUM(NSInteger, LWFace) { LWFaceSmall, LWFaceName, LWFaceNumber };

/// A picture of one pixel per dot.
@interface LWDotPicture : NSObject
@property (nonatomic, readonly) NSInteger columns, rows;
- (instancetype)initWithColumns:(NSInteger)columns rows:(NSInteger)rows phosphor:(LWPhosphor)phosphor;
/// Lights a rectangle of dots in a tone. `strength` below 1 mixes the tone into the unlit dots.
- (void)lightColumn:(NSInteger)column row:(NSInteger)row width:(NSInteger)width height:(NSInteger)height tone:(LWTone)tone strength:(CGFloat)strength;
/// Writes a text whose dots are `size` matrix dots wide and tall.
- (void)write:(NSString *)text column:(NSInteger)column row:(NSInteger)row size:(NSInteger)size tone:(LWTone)tone;
/// Writes a text in a face. Its first row is the upper edge of a line of `+rowsOfFace:`. The number face knows digits, the colon and the minus.
- (void)write:(NSString *)text column:(NSInteger)column row:(NSInteger)row face:(LWFace)face tone:(LWTone)tone;
/// Writes a sign of 5 x 7 dots, its rows from the top with the leftmost column in bit 4.
- (void)writeRows:(const uint8_t *)rows column:(NSInteger)column row:(NSInteger)row size:(NSInteger)size tone:(LWTone)tone;
/// The picture turned by a quarter to the right, for lettering that runs down.
- (LWDotPicture *)turned;
/// The picture for a layer's contents.
- (id)image;
/// The columns a text takes at a size, without the empty column behind its last character.
+ (NSInteger)columnsOfText:(NSString *)text size:(NSInteger)size;
+ (NSInteger)columnsOfText:(NSString *)text face:(LWFace)face;
/// A text that is too long for a number of columns, cut there and ended with an ellipsis. Numbers are never cut.
+ (NSString *)cutText:(NSString *)text toColumns:(NSInteger)columns face:(LWFace)face;
/// The rows of a line in a face.
+ (NSInteger)rowsOfFace:(LWFace)face;
@end

/// Whether the first letter of a text belongs to a script that runs from right to left.
BOOL LWRunsFromTheRight(NSString *text);

/// A field of dots with its unlit dots. Its `dots` layer measures in dots; put layers with dot pictures into it.
@interface LWDotField : CALayer
@property (nonatomic, readonly) CALayer *dots;
@property (nonatomic) LWPhosphor phosphor;
/// The mean color of resting dots and the gaps between them.
+ (NSColor *)restColor:(LWPhosphor)phosphor;
+ (instancetype)fieldWithColumns:(NSInteger)columns rows:(NSInteger)rows;
/// The size in points of a field.
+ (CGSize)sizeWithColumns:(NSInteger)columns rows:(NSInteger)rows;
/// The size of a display with a field of dots, and the place of the field in a display.
+ (CGSize)displaySizeWithColumns:(NSInteger)columns rows:(NSInteger)rows;
+ (CGRect)areaInDisplay:(CGRect)display;
/// A layer at a place in the field, measured in dots, that shows dot pictures without smoothing them.
+ (CALayer *)pictureLayerAtColumn:(NSInteger)column row:(NSInteger)row columns:(NSInteger)columns rows:(NSInteger)rows;
@end

/// Draws a display's dark frame with the glass in it, as large as `rect`.
void LWDrawDisplayFrame(CGContextRef context, CGRect rect, CGFloat corner);
/// Fills the dark ground that shows around the glass of a display and around the cover.
void LWDrawDisplayGround(CGContextRef context, CGPathRef hole);

NS_ASSUME_NONNULL_END
