//
//  Created by Frank Gregor on 11/03/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

NS_ASSUME_NONNULL_BEGIN

@interface NSImage (Playable)

/// What stands in for a cover until it arrives.
+ (NSImage *)channelPlaceholder;

/**
 A system symbol, drawn hierarchically in a colour of your choosing.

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
 The part of the image that carries ink, in the image's own coordinates.

 A symbol does not fill the image it arrives in, and it is rarely centred in it either. Anything that
 centres a symbol against something else centres this rather than the image, or the symbol sits off to
 one side by however far the two differ.

 @return The inked rectangle, or the whole image where nothing could be measured.
 */
@property (nonatomic, readonly) NSRect inkBounds;

/// The model identifier of this Mac, such as `Mac16,11`.
@property (class, nullable, nonatomic, readonly) NSString *currentDeviceModel;

/// The system image for this Mac's hardware model, or nil when macOS has no image for it.
@property (class, nullable, nonatomic, readonly) NSImage *currentDeviceImage;

@end

NS_ASSUME_NONNULL_END
