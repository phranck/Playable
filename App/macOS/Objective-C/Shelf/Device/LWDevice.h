//
//  LWDevice.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

/// The player as a device: one front plate with its cover, two pixel displays, its keys and the round switch that takes it out of the shelf.
///
/// The view only gives the plate room to move in. Clicks beside the plate go to what lies behind.
#import "LWModule.h"
#import "LWShelfPlayer.h"
#import "LWShelfSound.h"

NS_ASSUME_NONNULL_BEGIN

/// The width of the plate in its two forms, and its height when it stands free. It is always large there.
static const CGFloat LWLargeWidth = LWScaled(488), LWSmallWidth = LWScaled(87), LWLargeHeight = LWScaled(636);
/// The margin around the glass of the displays and the cover on the large plate, and around the keys.
static const CGFloat LWMargin = LWScaled(18);
/// Where the metal at the edge of the plate ends: the recesses of the displays and the slots of the keys begin on this line.
static const CGFloat LWMetalEdge = LWMargin - LWRecessWall;
/// The clear rim of the free window. It keeps the round corners the system cuts out of every window away from the device.
static const CGFloat LWFreeRim = 6;
/// The length of every move of the device, and its course.
static const CFTimeInterval LWMoveDuration = 0.6;
static const float LWMoveCurve[4] = {0.2f, 0.85f, 0.2f, 1};
/// Runs changes to layers with the device's course, or at once for a length of 0.
void LWMove(CFTimeInterval duration, void (^changes)(void));

/// What a shortcut acts on.
typedef NS_ENUM(NSInteger, LWDevicePart) { LWDevicePartCover, LWDevicePartPlay, LWDevicePartBack, LWDevicePartAhead, LWDevicePartAirPlay };

/// Shows the state of a player and its outputs and hands on what is pressed. Whoever holds it calls `-refresh:` after every change.
@interface LWDevice : NSView
/// What is heard.
@property (nonatomic, readonly) LWShelfPlayer *player;
/// Where it is heard.
@property (nonatomic, readonly) LWShelfSound *sound;
/// Everything there is to see, measured from the top left.
@property (nonatomic, readonly) CALayer *stage;
/// How loud each bar is right now.
@property (nonatomic, readonly) LWLevels *levels;
/// The plate's place in the view, from the top left.
@property (nonatomic, readonly) CGRect plate;
/// The form on the screen.
@property (nonatomic, readonly) BOOL large;
/// The color of all displays, taken from the defaults at the start.
@property (nonatomic, readonly) LWPhosphor phosphor;
/// The cover as a `CGImageRef`, or `nil` for the initial letter of the podcast.
@property (nonatomic, strong, nullable) id picture;
/// Whether the device stands outside the shelf. Its metal can be dragged there, and its cover changes no form.
@property (nonatomic) BOOL released;
/// Whether anybody can see the device. Its displays rest otherwise.
@property (nonatomic) BOOL awake;
/// Changes the form, and takes the device out of the shelf or puts it back.
@property (nonatomic, copy, nullable) void (^sizeAction)(void);
@property (nonatomic, copy, nullable) void (^shelfAction)(void);
/// Closes one level for the escape key. Returns whether there was one.
@property (nonatomic, copy, nullable) BOOL (^escapeAction)(void);
/// Opens an address, normally in the browser or in System Settings.
@property (nonatomic, copy, nullable) void (^opens)(NSURL *address);
/// A device for a player and its outputs. The defaults keep the color of the displays and know how the analyzer looks.
- (instancetype)initWithPlayer:(LWShelfPlayer *)player sound:(LWShelfSound *)sound defaults:(NSUserDefaults *)defaults NS_DESIGNATED_INITIALIZER;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
/// The width of the plate in a form. Large and with open speakers it grows to the right.
- (CGFloat)widthForLarge:(BOOL)large;
/// Gives the plate its place and its form.
- (void)setPlate:(CGRect)plate large:(BOOL)large duration:(CFTimeInterval)duration;
/// Shows the player's state anew. `rebuilds` draws the whole device again, for other colors or another language.
- (void)refresh:(BOOL)rebuilds;
/// Shows only the outputs anew. A hand on a fader asks for it many times a second.
- (void)showSound;
/// Whether a press lies on something that takes it, so that it does not move the window.
- (BOOL)keepsDragOfPress:(NSEvent *)press;
/// Whether the space key presses a control, because the keyboard has reached one.
@property (nonatomic, readonly) BOOL pressesFocus;
/// The place of a control in the view, from the top left, or `CGRectNull` where the present form has none.
- (CGRect)areaOfPart:(LWDevicePart)part;
/// Moves the levels on to a time and shows them.
- (void)tickAt:(CFTimeInterval)time;
/// How many pictures of the bars the clock has made.
@property (nonatomic, readonly) NSUInteger frames;
/// The speaker modules in sight.
@property (nonatomic, readonly) NSArray<LWModule *> *modules;
/// The controls of the present form.
@property (nonatomic, readonly) NSArray<LWControl *> *controls;
/// The play key, for a picture of it pressed.
@property (nonatomic, readonly) LWKey *playKey;
/// The button that separates the player from the shelf.
@property (nonatomic, readonly) LWRockerButton *shelfButton;
@end

NS_ASSUME_NONNULL_END
