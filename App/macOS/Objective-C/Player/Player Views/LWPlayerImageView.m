//
//  Created by Frank Gregor on 13/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWPlayerImageView.h"
#import "NSImage+Playable.h"

// What the symbols leave clear of the edges of the view they sit in. Both are drawn to the same height
// of mark rather than to the same point size, which is what makes them read as the same size beside
// one another.
static const CGFloat kSymbolInset = 2.0;

@interface LWPlayerImageView ()
@property (nonatomic, assign) NSSize contentSize;
@end

@implementation LWPlayerImageView

+ (instancetype)viewWithSize:(NSSize)viewSize {
    return [[[self class] alloc] initWithSize:viewSize];
}

- (instancetype)initWithSize:(NSSize)viewSize {
    return [self initWithSize:viewSize imageType:LWPlayerImageTypeUndefined];
}

+ (instancetype)viewWithSize:(NSSize)viewSize imageType:(LWPlayerImageType)imageType {
    return [[[self class] alloc] initWithSize:viewSize imageType:imageType];
}

- (instancetype)initWithSize:(NSSize)viewSize imageType:(LWPlayerImageType)imageType {
    self = [super initWithFrame:NSMakeRect(0.0, 0.0, viewSize.width, viewSize.height)];
    if (!self) return nil;

    self.wantsLayer = YES;
    self.translatesAutoresizingMaskIntoConstraints = NO;

    _contentSize = viewSize;
    _imageType = imageType;

    return self;
}

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];

    let symbol = self.symbol;
    if (!symbol) {
        return;
    }

    // Placed by its ink rather than by the image around it. A symbol's image carries whatever padding
    // the family needs to line up with its siblings, and centring that leaves the mark off centre.
    let ink = symbol.inkBounds;
    let origin = NSMakePoint(NSMidX(self.bounds) - NSMidX(ink), NSMidY(self.bounds) - NSMidY(ink));

    [symbol drawInRect:NSMakeRect(origin.x, origin.y, symbol.size.width, symbol.size.height)];
}

- (NSSize)intrinsicContentSize {
    return self.contentSize;
}

// MARK: - Custom Accessors

- (void)setImageType:(LWPlayerImageType)imageType {
    _imageType = imageType;
    [self setNeedsDisplay:YES];
}

- (void)setTintColor:(NSColor *)tintColor {
    _tintColor = tintColor;
    [self setNeedsDisplay:YES];
}

// MARK: - Private

// Built on every draw rather than kept, because a symbol holds the colour it was made with and this
// one follows the tint the player sets.
- (NSImage *)symbol {
    NSString *symbolName = nil;
    NSString *description = nil;

    switch (self.imageType) {
        case LWPlayerImageTypeUndefined:
            return nil;

        case LWPlayerImageTypeTimer:
            symbolName = kLWPlayingTimeSymbolName;
            description = NSLocalizedString(@"Playing time", @"Player symbol");
            break;

        case LWPlayerImageTypeListener:
            symbolName = kLWListenersSymbolName;
            description = NSLocalizedString(@"Listeners", @"Player symbol");
            break;
    }

    return [NSImage hierarchicalSymbolNamed:symbolName
                                  inkHeight:MIN(NSWidth(self.bounds), NSHeight(self.bounds)) - (2 * kSymbolInset)
                                      color:(self.tintColor ?: NSColor.labelColor)
                                description:description];
}

@end
