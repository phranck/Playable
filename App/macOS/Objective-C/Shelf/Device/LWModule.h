//
//  LWModule.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// One module of the speaker extension: a display, a motor fader and a key, let into the plate of the device.
#import "LWFader.h"
#import "LWReadout.h"

NS_ASSUME_NONNULL_BEGIN

/// The size of every module, from the recess of its display to the slot of its key and down to the baseline of the caption. The area of the fader reaches a little into the gap below.
static const CGSize LWModuleSize = {LWScaled(322), LWScaled(79)};
/// The corners of the glass of a small display.
static const CGFloat LWGlassCorner = LWScaled(4);

/// The colors every module of a device shares.
@interface LWModuleLook : NSObject
/// The color of the captions and scales.
@property (nonatomic, readonly) NSColor *ink;
/// The color of the displays. A module takes up another one with `-recolor`.
@property (nonatomic) LWPhosphor phosphor;
/// Colors for the modules of a device.
- (instancetype)initWithInk:(NSColor *)ink phosphor:(LWPhosphor)phosphor;
@end

/// A display with two lines, and where they are asked for a fader and a key.
@interface LWModule : NSObject
/// Everything there is to see of it.
@property (nonatomic, readonly) CALayer *layer;
/// The upper left corner on the plate of the device.
@property (nonatomic) CGPoint place;
/// What VoiceOver reads of the display.
@property (nonatomic, readonly) LWRegion *text;
/// Its volume.
@property (nonatomic, readonly, nullable) LWFader *fader;
/// What switches it.
@property (nonatomic, readonly, nullable) LWKey *key;
/// Everything VoiceOver finds in it, in reading order.
@property (nonatomic, readonly) NSArray<LWControl *> *controls;
/// A module with a fader has a key as well. Without a key, the display takes the whole width. A key whose lamp says enough has no caption.
- (instancetype)initWithLook:(LWModuleLook *)look name:(NSString *)name caption:(nullable NSString *)caption keyName:(nullable NSString *)keyName finish:(LWKeyFinish)finish fader:(BOOL)fader lamp:(uint32_t)lamp;
/// Shows the two lines. The display of a module without sound is dim. A reason is what VoiceOver and a resting pointer read instead of a
/// shortened detail.
- (void)showName:(NSString *)name detail:(NSString *)detail reason:(nullable NSString *)reason lit:(BOOL)lit;
/// Takes up the color of the look, softly.
- (void)recolor;
/// Shows the state of the key: down with a lit lamp, or a blinking lamp while something is under way.
- (void)showOn:(BOOL)on busy:(BOOL)busy;
@end

NS_ASSUME_NONNULL_END
