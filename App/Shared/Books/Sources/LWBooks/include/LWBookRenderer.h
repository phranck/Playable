//
//  LWBookRenderer.h
//  Copyright © 2026 LAYERED. All rights reserved.
//

@import CoreGraphics;
@import Foundation;
#import <book.h>

NS_ASSUME_NONNULL_BEGIN

/// What one podcast contributes to its book. The renderer takes a copy, so a book can be changed afterwards.
@interface LWBook : NSObject <NSCopying>
/// Permanent ID of the podcast. Everything that makes this book unique follows from it.
@property (nonatomic, copy) NSString *identifier;
/// Title printed on spine and front.
@property (nonatomic, copy) NSString *title;
/// Description printed on the front.
@property (nonatomic, copy) NSString *text;
/// Who makes the podcast, on a line of its own above the description, or `nil`.
@property (nonatomic, copy, nullable) NSString *creator;
/// Color of the book as `0xRRGGBB`.
@property (nonatomic) uint32_t groundColor;
/// Color of the lettering as `0xRRGGBB`.
@property (nonatomic) uint32_t inkColor;
/// Number of the binding from the directory, 1 to `BOOK_BINDINGS`, or 0 if the permanent ID decides.
@property (nonatomic) int binding;
/// Spines of English podcasts always read from top to bottom.
@property (nonatomic, getter=isEnglish) BOOL english;
/// Offset of the worn edges in points. Neighbors with different offsets do not look alike.
@property (nonatomic) CGFloat wear;
/// Small addition behind the title on the spine, such as "Live since 34 min".
@property (nonatomic, copy, nullable) NSString *note;
/// Whether the note may end in an ellipsis, such as the title of an episode. Else it is left out where it has no room.
@property (nonatomic, getter=isShortNote) BOOL shortNote;
/// Whether the podcast is on air. Its spine is lettered larger.
@property (nonatomic, getter=isLive) BOOL live;
/// Whether the note is as strong as the title, for whoever needs more contrast.
@property (nonatomic, getter=isStrongNote) BOOL strongNote;
/// Height above the image of the spine that stays free for the controls of the host, in points.
@property (nonatomic) CGFloat controlsHeight;
/// Height above the controls that the title leaves free as well, in points. The note may stand there.
@property (nonatomic) CGFloat titleReserve;
/// Whether the front has a compact head and below it a glued-on sheet for contents of the host.
@property (nonatomic) BOOL hasContents;
/// Color of that sheet as `0xRRGGBB`.
@property (nonatomic) uint32_t paperColor;
/// Cover of the podcast. Without one its place shows the color of the book.
@property (nonatomic, nullable) CGImageRef cover;
/// Distance from the lower edge of the spine to the upper edge of its image. Live controls stand above it.
/// @param width Width of the spine in points.
/// @return The distance in points.
- (CGFloat)spineFootForWidth:(CGFloat)width;
/// Ground of a button on the front. It suits what the button stands on, which some bindings make of paper.
/// @param filled YES for the first button, which has the color of the lettering.
/// @param state What the pointer does to the button.
/// @return The color as 0xRRGGBB.
- (uint32_t)buttonColorFilled:(BOOL)filled state:(book_button_state)state;
@end

/// A button on a front: its place and the finished lettering for both of its states.
@interface LWBookButton : NSObject
/// Place on the front in points, measured from the top left corner.
@property (nonatomic, readonly) CGRect frame;
/// Whether it stands out from the others.
@property (nonatomic, readonly, getter=isFilled) BOOL filled;
/// Lettering before and after pressing, each as large as the button.
@property (nonatomic, readonly) NSArray *labels;
/// The same two titles as text, for VoiceOver.
@property (nonatomic, copy, readonly) NSArray<NSString *> *titles;
/// A picture in the middle of a button without lettering, in anything a layer can show and in its own size. The host sets it.
@property (nonatomic, nullable) id picture;
/// What a button without lettering is called, for VoiceOver and for its tooltip. The host sets it.
@property (nonatomic, copy, nullable) NSString *name;
@end

/// A painted front and the places on it that can be operated.
@interface LWBookFront : NSObject
/// Everything printed on the front except for description and buttons, as `CGImageRef`.
@property (nonatomic, readonly) id image;
/// The whole description on a clear ground, as `CGImageRef`. It scrolls in the window `layout.text`.
/// Above a sheet it is only as high as that window and may end in an ellipsis.
@property (nonatomic, readonly, nullable) id textImage;
/// Places on the front in points.
@property (nonatomic, readonly) book_layout layout;
/// The buttons from left to right. The first one is filled with the color of the lettering.
@property (nonatomic, readonly) NSArray<LWBookButton *> *buttons;
/// Whether the buttons lie within `layout.actions`. If not, the row runs over the right edge of that room, and shorter titles,
/// fewer buttons or a larger front are needed.
@property (nonatomic, readonly) BOOL buttonsFit;
@end

/// Paints books away from the main thread, one after the other, and delivers finished pictures.
@interface LWBookRenderer : NSObject
/// The renderer of this process. It loads the bundled fonts and textures with its first book.
@property (class, nonatomic, readonly) LWBookRenderer *sharedRenderer;
- (instancetype)init NS_UNAVAILABLE;

/// Delivers all pictures asked for from now on in the colors of a screen. They look the same, but Core Animation can take them as
/// they are, where it would otherwise convert them on the main thread.
/// @param space The color space of the screen, or `NULL` to leave the pictures in sRGB, which is how they are painted.
- (void)useColorsOfScreen:(nullable CGColorSpaceRef)space;

/// Paints a spine.
/// @param book The book.
/// @param size Size in points.
/// @param scale Pixels per point.
/// @param completion Receives a `CGImageRef` on the main thread, or `nil` for an impossible size, and how far down its title
/// reaches in points, `0` without any. The note stands below that.
- (void)paintSpineOfBook:(LWBook *)book size:(CGSize)size scale:(CGFloat)scale completion:(void (^)(id _Nullable image, CGFloat titleEnd))completion;

/// Paints a front with its description and buttons.
/// @param book The book.
/// @param size Size in points.
/// @param scale Pixels per point.
/// @param titles Two titles per button, before and after pressing. A button with empty ones is round. Buttons without room in the row go into the next one.
/// @param filled The index of the button that stands out, or `NSNotFound`.
/// @param completion Receives the front on the main thread, or `nil` for an impossible size.
- (void)paintFrontOfBook:(LWBook *)book
                    size:(CGSize)size
                   scale:(CGFloat)scale
            buttonTitles:(NSArray<NSArray<NSString *> *> *)titles
                  filled:(NSUInteger)filled
              completion:(void (^)(LWBookFront *_Nullable front))completion;
@end

NS_ASSUME_NONNULL_END
