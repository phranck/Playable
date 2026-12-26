//
//  LWShelfStage.h
//  A shelf window far outside of every screen, for looking at it.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfExample.h"
#import "LWBookSpineView.h"
#import "LWBookView.h"
#import "LWShelfCommands.h"
#import "LWShelfPages.h"
#import "LWShelfRowView.h"
#import "LWShelfSheetView.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"

NS_ASSUME_NONNULL_BEGIN

/// Shows the shelf to the window server without showing it to anybody. It never becomes active or key.
@interface LWShelfStage : NSObject

/**
 Opens the window behind all others, left of every screen.

 @param size   The size of the window in points.
 @param count  How many podcasts the listener follows.
 @param isDark Whether the appearance is dark.
 @return The stage with everything painted.
 */
- (instancetype)initWithSize:(CGSize)size subscriptions:(NSUInteger)count dark:(BOOL)isDark;

/**
 Opens the window with podcasts of one's own choice and with all pages.

 @param size    The size of the window in points.
 @param example The podcasts.
 @param isDark  Whether the appearance is dark.
 @return The stage with everything painted.
 */
- (instancetype)initWithSize:(CGSize)size example:(LWShelfExample *)example dark:(BOOL)isDark NS_DESIGNATED_INITIALIZER;
- (instancetype)init NS_UNAVAILABLE;

@property (nonatomic, readonly) LWShelfExample *example;
@property (nonatomic, readonly) LWShelfView *shelf;
@property (nonatomic, readonly) LWShelfWindow *window;
/// The keys of the window.
@property (nonatomic, readonly) LWShelfCommands *commands;

/// What the pages remember. Each stage starts without anything.
@property (nonatomic, readonly) NSUserDefaults *defaults;

/// Whether the window pretends that somebody looks at it, which lets its bars move. `YES` at first.
@property (nonatomic, getter=isWatched) BOOL watched;

/// Whether another app is active. The window is still seen then, but not watched.
@property (nonatomic) BOOL isInBackground;

/// What stands in the open sheet, or `nil`.
@property (nonatomic, readonly, nullable) __kindof LWShelfSheetView *sheet;

/**
 Every visible view of a class below another one, from top to bottom and from left to right.

 @param viewClass The class.
 @param view      Where to look.
 */
- (NSArray<__kindof NSView *> *)viewsOfClass:(Class)viewClass in:(NSView *)view;

/// Presses a key as the keyboard does. The window answers it although it is not key.
- (void)press:(NSString *)characters modifiers:(NSEventModifierFlags)modifiers;

/// Holds modifier keys, or lets them go with 0.
- (void)hold:(NSEventModifierFlags)modifiers;

/// The presses that would have moved the window, each as the event the move starts from. The window stays where it is.
@property (nonatomic, readonly) NSArray<NSEvent *> *drags;

/**
 An event of the left mouse button.

 @param type  Down, dragged or up.
 @param point Where in the window, counted from its lower left corner.
 */
- (NSEvent *)event:(NSEventType)type at:(NSPoint)point;

/// Hands the window an event of the left mouse button, as the system does.
- (void)send:(NSEventType)type at:(NSPoint)point;

/// Presses the left mouse button and lets it go at the same point.
- (void)clickAt:(NSPoint)point;

/// A point in the window where only the shelf itself lies, with no book, page or spine on it.
@property (nonatomic, readonly) NSPoint freePoint;

/// Presses the left mouse button, moves 9 points to the right and lets it go there.
- (void)dragFrom:(NSPoint)point;

/// Everything VoiceOver finds in the shelf, in its order.
@property (nonatomic, readonly) NSArray<id<NSAccessibility>> *elements;

/// What the window had VoiceOver say, the latest last. Nothing is heard.
@property (nonatomic, readonly) NSArray<NSString *> *announcements;

/// The view that lets the books stand, lean and scroll.
@property (nonatomic, readonly) LWShelfRowView *row;

/// All spines, also those that are about to fade, from left to right.
@property (nonatomic, readonly) NSArray<LWBookSpineView *> *bookSpines;

/// The spine of a podcast, or `nil` where none is on screen.
- (nullable LWBookSpineView *)spineOf:(NSString *)identifier;

/// The books outside of the shelf, the latest one last.
- (NSArray<LWBookView *> *)booksOutside;

/// Lets the run loop work for a while.
- (void)wait:(NSTimeInterval)duration;

/// Waits until something is so, at most ten seconds, and says whether it is.
- (BOOL)waitFor:(BOOL (^)(void))condition;

/// What the window server shows right now, also in the middle of a motion.
- (NSBitmapImageRep *)picture;

/**
 Keeps the current picture in the temporary folder of the test host, below `Shelf`.

 @param name The file name without extension.
 */
- (void)keep:(NSString *)name;

/// What a window shows, also outside of every screen.
+ (NSBitmapImageRep *)pictureOfWindow:(NSWindow *)window;

/// Stores a picture like `keep:`.
+ (void)keepPicture:(NSBitmapImageRep *)picture named:(NSString *)name;

/// Closes the window.
- (void)close;

@end

NS_ASSUME_NONNULL_END
