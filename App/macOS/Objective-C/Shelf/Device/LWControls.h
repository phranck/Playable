//
//  LWControls.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// The parts of a front panel that both devices use: metal, keys with their lights and the fader.
#import "LWDotMatrix.h"

NS_ASSUME_NONNULL_BEGIN

/// The colors of the panel, 0xRRGGBB.
static const uint32_t LWWhiteLight = 0xF1F4FF, LWRedLight = 0xFF3B2B, LWYellowShade = 0xEFB051;
/// The light of a yellow and of a green LED. The yellow stays clear of the orange of the play key.
static const uint32_t LWYellowLight = 0xEFDD58, LWGreenLight = 0x7FD164;

/// Lays the fine grain of painted metal over a path.
void LWDrawGrain(CGContextRef context, CGPathRef path);
/// A printed caption. Its color never changes, because the lamps say what is on and what can be used. Its layer is as wide as the text, and its baseline lies `LWCaptionBase` below its upper edge.
CALayer *LWCaption(NSString *text, NSColor *ink);
/// Where a caption stands in its layer.
static const CGFloat LWCaptionBase = LWScaled(12);
/// Puts a caption's middle and baseline to a place.
void LWPlaceCaption(CALayer *caption, CGFloat center, CGFloat baseline);

/// The radius of every lamp, and how far its middle lies above the slot or the round button it belongs to.
static const CGFloat LWLampRadius = LWScaled(4), LWLampRise = LWScaled(12);

/// A light in a panel.
@interface LWLamp : CALayer
/// Whether it gives light.
@property (nonatomic, getter=isLit) BOOL lit;
/// Whether the lamp blinks while it is lit. With reduced motion it stays lit instead.
@property (nonatomic) BOOL blinks;
/// Whether it blinks calmly, with a light that comes and goes softly once in three seconds.
@property (nonatomic) BOOL calm;
/// The color of its light, 0xRRGGBB.
@property (nonatomic) uint32_t color;
/// Whether the light is nearly white in its middle, so that a lamp beside a key of its own color is clearly lit.
@property (nonatomic) BOOL brightCore;
/// A lamp around a center.
+ (instancetype)lampAt:(CGPoint)center color:(uint32_t)color;
@end

/// The finish of a key: the gray of the panel's keys, or the yellow of NeXTsound's push keys.
typedef NS_ENUM(NSInteger, LWKeyFinish) { LWKeyGray, LWKeyYellow };

/// Something on a device that takes the pointer. It draws itself into its layer and speaks for itself to VoiceOver.
@interface LWControl : NSAccessibilityElement
/// The area that takes the pointer, in the device's coordinates.
@property (nonatomic) CGRect area;
/// What there is to see of it.
@property (nonatomic, readonly) CALayer *layer;
/// Whether it does anything. It looks the same either way.
@property (nonatomic, getter=isEnabled) BOOL enabled;
/// Where the layer that holds this control begins on the device. Set it before `area`.
@property (nonatomic) CGPoint origin;
/// Turns an area of the device into one on the screen, for VoiceOver.
@property (nonatomic, copy, nullable) NSRect (^screenFrame)(CGRect area);
/// What a resting pointer reads, where a display shows only a few words of it.
@property (nonatomic, copy, nullable) NSString *hint;
/// What VoiceOver finds around it.
@property (nonatomic, weak, nullable) id parent;
/// The pointer goes down on the control, moves on, and is let go. Points are those of the device.
- (void)pressAt:(CGPoint)point;
- (void)dragTo:(CGPoint)point;
- (void)releaseAt:(CGPoint)point;
/// Takes a key while the control has the focus. Returns whether it had a use for it.
- (BOOL)takeKey:(unichar)key;
@end

/// An area without a look of its own, such as a display or the cover. Its blocks take points from its own top left.
@interface LWRegion : LWControl
/// The pointer went down, moved on, and was let go.
@property (nonatomic, copy, nullable) void (^pressed)(CGPoint point);
@property (nonatomic, copy, nullable) void (^dragged)(CGPoint point);
@property (nonatomic, copy, nullable) void (^released)(CGPoint point);
/// What VoiceOver's press and its steps up and down do. A space bar presses as well.
@property (nonatomic, copy, nullable) void (^chosen)(void);
@property (nonatomic, copy, nullable) void (^stepped)(NSInteger direction);
/// Tells its value when VoiceOver asks, for one that changes all the time.
@property (nonatomic, copy, nullable) NSString *(^told)(void);
@end

/// A push key in one of the two finishes.
@interface LWKey : LWControl
/// Whether the key stays down on its own, as the chosen key of a bank does.
@property (nonatomic, getter=isLatched) BOOL latched;
/// Whether the key acts as soon as it goes down, as a station key does that releases its neighbor.
@property (nonatomic) BOOL actsAtOnce;
/// What pressing it does.
@property (nonatomic, copy, nullable) void (^action)(void);
/// How it looks, for its whole life.
@property (nonatomic, readonly) LWKeyFinish finish;
/// The light above it, which follows `latched`.
@property (nonatomic, nullable) LWLamp *lamp;
/// The lettering on the plate that says what the key does. The key itself is blank.
@property (nonatomic, nullable) CALayer *caption;
/// The size of the deck's keys.
@property (class, nonatomic, readonly) CGSize deckSize;
/// A key in an area of the device. VoiceOver reads its name.
+ (instancetype)keyAt:(CGRect)area finish:(LWKeyFinish)finish name:(NSString *)name;
@end

/// How wide the dark slot shows around a key and the round button.
static const CGFloat LWSlotWall = 2;
/// The slot a part lies in, drawn `LWSlotWall` larger than the part on every side. `corner` is that of the part.
void LWDrawSlot(CGContextRef context, CGRect keys, CGFloat corner);
/// From one key of a bank to the next. A slot parts them that is as wide as the one around them.
static const CGFloat LWBankStep = 2 * LWScaled(23) + LWSlotWall;
/// The slot for a number of keys side by side. Its layer begins `LWSlotWall` before the first key, where the metal ends.
CALayer *LWKeyBank(NSInteger count);

/// The size of the area in which the round button takes the pointer.
static const CGFloat LWPushSize = 2 * LWScaled(26);

/// The round rocker switch of the panel. It lies in the same slot as a key, never goes down, and rests tipped to one side or the other.
@interface LWRockerButton : LWControl
/// Whether it rests tipped to its other side. It follows the state it switches, not the pointer.
@property (nonatomic) BOOL tipped;
/// What pressing it does.
@property (nonatomic, copy, nullable) void (^action)(void);
/// A button whose area begins at a point of the device. VoiceOver reads its name.
+ (instancetype)buttonAt:(CGPoint)origin name:(NSString *)name;
@end

NS_ASSUME_NONNULL_END
