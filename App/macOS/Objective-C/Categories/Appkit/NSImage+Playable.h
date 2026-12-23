//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

@interface NSImage (Playable)

+ (NSImage *)applicationIcon;
+ (NSImage *)alertSignInfo;
+ (NSImage *)alertSignError;
+ (NSImage *)channelPlaceholder;

/// An untinted template symbol. Native toolbar controls determine its color and interaction states.
+ (nullable NSImage *)toolbarSymbolNamed:(NSString *)symbolName description:(nullable NSString *)description;

/// A template symbol with a 16-point visible height for the search and account action buttons.
+ (nullable NSImage *)toolbarActionSymbolNamed:(NSString *)symbolName description:(nullable NSString *)description;

/**
 A system symbol, drawn hierarchically.

 @param symbolName  The SF Symbol name.
 @param pointSize   How large to draw it.
 @param description What the symbol shows, read out by VoiceOver.
 @return The symbol, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName
                                    pointSize:(CGFloat)pointSize
                                  description:(NSString *)description;

/**
 The same symbol in a colour of your choosing.

 A colour is baked into the image, so a caller whose colour follows the appearance builds the symbol
 whilst drawing rather than keeping one.

 @param symbolName  The SF Symbol name.
 @param pointSize   How large to draw it.
 @param color       The colour its layers are shaded from.
 @param description What the symbol shows, read out by VoiceOver.
 @return The symbol, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName
                                    pointSize:(CGFloat)pointSize
                                        color:(NSColor *)color
                                  description:(NSString *)description;

/**
 The same symbol drawn so that its mark stands a given height, whatever point size that takes.

 Two symbols asked for the same point size do not come out the same size on screen: at 17 points
 `clock.circle` draws 17 points of mark and `hifispeaker.2.fill` draws 19.25, so the clock reads as the
 smaller of the two beside it. Asking for a height instead is asking for what the eye compares.

 The mark is measured and the point size corrected until the two agree, which costs a rasterisation
 per pass and is therefore for a symbol drawn beside another one rather than for every symbol.

 @param inkHeight   How tall the drawn mark is to be, in points.
 @param color       The colour its layers are shaded from.
 @param description What the symbol shows, read out by VoiceOver.
 @return The symbol, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)hierarchicalSymbolNamed:(NSString *)symbolName
                                    inkHeight:(CGFloat)inkHeight
                                        color:(NSColor *)color
                                  description:(NSString *)description;

/**
 A system symbol drawn in more than one colour.

 The colours are handed to the symbol's layers in order, so a symbol of two layers takes the first two.

 @param symbolName    The SF Symbol name.
 @param pointSize     How large to draw it.
 @param paletteColors One colour per layer, outermost first.
 @param description   What the symbol shows, read out by VoiceOver.
 @return The symbol, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)paletteSymbolNamed:(NSString *)symbolName
                               pointSize:(CGFloat)pointSize
                           paletteColors:(NSArray<NSColor *> *)paletteColors
                             description:(NSString *)description;

/**
 A plain symbol on a filled circle, with a rim stroked on the circle's edge.

 The rim is a stroke rather than the symbol drawn behind itself several times over, so it is the same
 width all the way round. What goes in is a plain glyph in one colour; the circle and the rim are
 drawn here.

 @param symbolName     The SF Symbol name, without a `.circle.fill` of its own.
 @param diameter       How wide the circle is. The rim is stroked on its edge, so the mark comes out
                       this wide plus one rim.
 @param glyphPointSize How large to draw the glyph on it.
 @param fillColor      What the circle is filled with.
 @param rimColor    The rim around it.
 @param rimWidth    How wide that rim is.
 @param description What the symbol shows, read out by VoiceOver.
 @return The mark, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)circledSymbolNamed:(NSString *)symbolName
                                diameter:(CGFloat)diameter
                          glyphPointSize:(CGFloat)glyphPointSize
                               fillColor:(NSColor *)fillColor
                                rimColor:(NSColor *)rimColor
                                rimWidth:(CGFloat)rimWidth
                             description:(NSString *)description;

/**
 A system symbol with a line drawn round its outline.

 The outline is the symbol's own shape, not a box around it, so a star comes out as a star with a rim.
 That rim is what keeps the symbol readable on artwork of any colour.

 @param symbolName   The SF Symbol name.
 @param pointSize    How large to draw it.
 @param fillColors   One colour per layer of the symbol. A symbol of two layers, such as a glyph inside
                     a filled circle, needs two, or both layers come out the same colour and the glyph
                     disappears into the shape behind it.
 @param outlineColor The colour of the rim.
 @param outlineWidth How thick the rim is, in points.
 @param description  What the symbol shows, read out by VoiceOver.
 @return The symbol, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)outlinedSymbolNamed:(NSString *)symbolName
                                pointSize:(CGFloat)pointSize
                               fillColors:(NSArray<NSColor *> *)fillColors
                             outlineColor:(NSColor *)outlineColor
                             outlineWidth:(CGFloat)outlineWidth
                              description:(NSString *)description;

/**
 The one colour this picture stands for, ready to be used as a tint.

 It is the average of every pixel, read by drawing the image into a single one, and then brought into a
 band of colour and brightness. An average taken straight off artwork is usually a muddy mid grey that
 reads as no colour at all, and a cover that happens to be nearly white or nearly black gives a tint
 nothing can be drawn on. What comes back is that average pulled towards a colour a bar can be painted
 in, which is a deliberate departure from the picture rather than a faithful reading of it.

 @return The colour, or nil where the image carries nothing to read.
 */
@property (nullable, nonatomic, readonly) NSColor *averageColor;

/**
 The part of the image that carries ink, in the image's own coordinates.

 A symbol does not fill the image it arrives in, and it is rarely centred in it either. Anything that
 centres a symbol against something else centres this rather than the image, or the symbol sits off to
 one side by however far the two differ.

 @return The inked rectangle, or the whole image where nothing could be measured.
 */
@property (nonatomic, readonly) NSRect inkBounds;

/// The system image for this Mac's hardware model, or nil when macOS has no image for it.
@property (class, nullable, nonatomic, readonly) NSImage *currentDeviceImage;

/**
 The mark a subscription carries, in the one colouring it has everywhere it appears.

 The button in a grid item's overlay and the badge on the corner of a cover are the same mark at two
 sizes, so how it is drawn is decided here and neither of them repeats it.

 @param symbolName  The SF Symbol name, which differs by the action offered: a thumb up to subscribe, a
                    thumb down to unsubscribe.
 @param pointSize   How large to draw it.
 @param description What the symbol shows, read out by VoiceOver.
 @return The symbol, or nil when this system carries no symbol under that name.
 */
+ (nullable NSImage *)subscriptionSymbolNamed:(NSString *)symbolName
                                    pointSize:(CGFloat)pointSize
                                  description:(NSString *)description;

@end

NS_ASSUME_NONNULL_END
