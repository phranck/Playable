//
//  LWFader.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// The motor fader of a speaker module: a cap in a horizontal slot with a scale above.
#import "LWControls.h"

NS_ASSUME_NONNULL_BEGIN

/// A volume from 0 to 1 that a hand, the keys, the wheel, VoiceOver and a motor move.
@interface LWFader : LWControl
/// Where the fader stands or is going to, from 0 to 1.
@property (nonatomic, readonly) double level;
/// Whether a hand holds the cap. The motor rests then.
@property (nonatomic, readonly) BOOL held;
/// Whether nobody knows the level. The cap then rests at the lower end, which VoiceOver does not take for silence.
@property (nonatomic) BOOL unknown;
/// Called with each level a hand, a key, the wheel or VoiceOver sets, and once more when a hand lets go.
@property (nonatomic, copy, nullable) void (^changed)(double level);
/// A fader that takes the pointer in an area. Its slot begins and ends the inset inside of it.
+ (instancetype)faderAt:(CGRect)area inset:(CGFloat)inset name:(NSString *)name;
/// Sends the cap to a level, with the motor or at once. A held cap stays in the hand.
- (void)goTo:(double)level motor:(BOOL)motor;
/// Changes the level by hundredths.
- (void)turnBy:(NSInteger)hundredths;
@end

/// The height of the area that takes the pointer. It is larger than the cap, so the cap is easy to take hold of. Like the cap it is odd,
/// which puts both on whole points.
static const CGFloat LWFaderHeight = 25;
/// Draws slot and scale into the plate below a fader with the same area and inset.
void LWDrawFaderSlot(CGContextRef context, CGRect area, CGFloat inset, NSColor *ink);

NS_ASSUME_NONNULL_END
