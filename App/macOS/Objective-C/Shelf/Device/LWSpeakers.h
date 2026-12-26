//
//  LWSpeakers.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// The extension of the large device for AirPlay: one module for all outputs together, one for this Mac, one for each speaker, and the keys that turn the pages.
#import "LWModule.h"
#import "LWShelfPlayer.h"
#import "LWShelfSound.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows the outputs of a sound as modules. Nothing of it is seen on a plate without extension.
@interface LWSpeakers : NSObject
/// Everything there is to see, in the coordinates of the plate.
@property (nonatomic, readonly) CALayer *layer;
/// What takes the pointer right now.
@property (nonatomic, readonly) NSArray<LWControl *> *controls;
/// The modules in sight, for the checks.
@property (nonatomic, readonly) NSArray<LWModule *> *shown;
/// Called when the modules have moved or others have come.
@property (nonatomic, copy, nullable) void (^moved)(void);
/// How much wider the plate gets.
@property (class, nonatomic, readonly) CGFloat width;
/// Opens an address in System Settings.
@property (nonatomic, copy, nullable) void (^opens)(NSURL *address);
/// `left` is where the extension begins.
- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound look:(LWModuleLook *)look left:(CGFloat)left;
/// Places the modules on a plate. `keyTop` and `captionLine` are the bottom row of keys of the device.
- (void)layOut:(CGSize)plate keyTop:(CGFloat)keyTop captionLine:(CGFloat)captionLine duration:(CFTimeInterval)duration;
/// Shows what fits on a plate of a width, or nothing on one without extension.
- (void)openTo:(CGFloat)width duration:(CFTimeInterval)duration;
/// Shows the state of the sound anew.
- (void)show;
/// Gives all displays of the extension another color, softly.
- (void)recolor:(LWPhosphor)phosphor;
/// Moves the modules by whole rows, wherever the pointer is. A fader below it keeps its volume.
- (void)scroll:(NSEvent *)event;
@end

NS_ASSUME_NONNULL_END
