//
//  LWChoiceControl.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChoiceControl.h"
#import "LWPillButton.h"
#import "LWShelfLettering.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

const CGFloat LWChoiceReach = 4;

static const CGFloat kGap = 6;
/// Underlined words: the room between their letters, the height of a row and that of the line at its lower edge.
static const CGFloat kWordGap = 20, kWordHeight = 30, kLineHeight = 2;
/// The line below a sign, which is wider than each of them.
static const CGFloat kIconWidth = 20;
/// A card: the room around its picture and its word, that between the two, the height of the word and the radius of the corners.
static const CGFloat kCardPadding = 7, kCardGap = 5, kCardWordHeight = 18, kCardRadius = 12;

/// One word of a choice.
@interface LWChoicePill : LWPillButton
/// Moves the focus by a number of pills.
@property (nonatomic, copy, nullable) void (^step)(NSInteger step);
/// Whether it is a word with a line instead of a pill.
@property (nonatomic, getter=isUnderlined) BOOL underlined;
/// What stands above the word, which makes the pill a card.
@property (nonatomic, strong, nullable) NSImage *picture;
@property (nonatomic, readonly) CGFloat rowHeight;
@end

@implementation LWChoicePill

- (CGFloat)rowHeight {
    if (self.picture) return kCardPadding + self.picture.size.height + kCardGap + kCardWordHeight + kCardPadding;
    return self.isUnderlined ? kWordHeight : LWPillHeight;
}

- (LWShelfLettering *)cardWordWithWeight:(NSFontWeight)weight limit:(CGFloat)limit {
    return [[LWShelfLettering alloc] initWithText:self.title font:[NSFont systemFontOfSize:14 weight:weight] limit:limit];
}

- (void)drawCard {
    let ink = [self drawGroundWithRadius:kCardRadius];
    let size = self.picture.size;
    let middle = NSMidX(self.bounds);
    [self.picture drawInRect:NSMakeRect(round(middle - size.width / 2), kCardPadding, size.width, size.height) fromRect:NSZeroRect
                   operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    // The advance of a line is a little wider than its ink, which must not cost it a letter.
    let word = [self cardWordWithWeight:self.isChosen ? LWShelfStrongWeight : self.weight limit:NSWidth(self.bounds) - 2 * kCardPadding + 4];
    [word drawAtLeft:middle - word.width / 2 middle:NSHeight(self.bounds) - kCardPadding - kCardWordHeight / 2 color:ink];
}

- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (id)accessibilityValue { return @(self.isChosen); }

- (LWShelfLettering *)wordWithWeight:(NSFontWeight)weight {
    return [[LWShelfLettering alloc] initWithText:self.title font:[NSFont systemFontOfSize:15 weight:weight] limit:CGFLOAT_MAX];
}

/// As wide as the chosen word, which is stronger, so choosing moves nothing.
- (NSSize)intrinsicContentSize {
    if (self.picture) {
        let content = MAX(self.picture.size.width, ceil([self cardWordWithWeight:LWShelfStrongWeight limit:CGFLOAT_MAX].width));
        return NSMakeSize(content + 2 * kCardPadding, self.rowHeight);
    }
    if (!self.isUnderlined) return super.intrinsicContentSize;
    if (self.icon) return NSMakeSize(kIconWidth + 2 * LWChoiceReach, kWordHeight);
    return NSMakeSize(ceil([self wordWithWeight:LWShelfStrongWeight].width) + 2 * LWChoiceReach, kWordHeight);
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (self.isUnderlined) self.layer.cornerRadius = LWChoiceReach;
    else if (self.picture) self.layer.cornerRadius = kCardRadius;
}

- (void)drawRect:(NSRect)dirtyRect {
    if (self.picture) {
        [self drawCard];
        return;
    }
    if (!self.isUnderlined) {
        [super drawRect:dirtyRect];
        return;
    }
    let color = self.isChosen || self.isLit ? NSColor.shelfTextColor : NSColor.shelfSecondaryTextColor;
    let middle = (NSHeight(self.bounds) - kLineHeight) / 2;
    if (self.icon) [self drawIconAround:NSMakePoint(NSMidX(self.bounds), middle) color:color];
    else [[self wordWithWeight:self.isChosen ? LWShelfStrongWeight : NSFontWeightRegular] drawAtLeft:LWChoiceReach middle:middle color:color];
    if (!self.isChosen) return;

    [NSColor.shelfTextColor setFill];
    NSRectFill(NSMakeRect(LWChoiceReach, NSHeight(self.bounds) - kLineHeight, NSWidth(self.bounds) - 2 * LWChoiceReach, kLineHeight));
}

- (void)keyDown:(NSEvent *)event {
    let step = [LWShelfControl stepOfEvent:event];
    if (step && self.step) self.step(step);
    else [super keyDown:event];
}

@end

@implementation LWChoiceControl {
    NSArray<LWChoicePill *> *_pills;
}

- (instancetype)initWithName:(NSString *)name options:(NSArray<NSString *> *)options {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _chosenIndex = NSNotFound;
    _enabled = YES;
    self.accessibilityElement = YES;
    self.accessibilityRole = NSAccessibilityRadioGroupRole;
    self.accessibilityLabel = name;

    let pills = [NSMutableArray<LWChoicePill *> new];
    @weakify(self);
    for (NSString *option in options) {
        let pill = [[LWChoicePill alloc] initWithTitle:option height:LWPillHeight];
        let index = (NSInteger)pills.count;
        pill.weight = NSFontWeightRegular;
        pill.action = ^{
            @strongify(self);
            self.chosenIndex = index;
            if (self.choose) self.choose(index);
        };
        pill.step = ^(NSInteger step) {
            @strongify(self);
            [self focusPillAtIndex:index + step];
        };
        [pills addObject:pill];
        [self addSubview:pill];
    }
    _pills = pills;
    [self setFrameSize:self.intrinsicContentSize];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(redrawPictures) name:NSSystemColorsDidChangeNotification object:nil];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)focusPillAtIndex:(NSInteger)index {
    if (index >= 0 && index < (NSInteger)_pills.count) [self.window makeFirstResponder:_pills[(NSUInteger)index]];
}

- (void)setChosenIndex:(NSInteger)chosenIndex {
    _chosenIndex = chosenIndex;
    [_pills enumerateObjectsUsingBlock:^(LWChoicePill *pill, NSUInteger index, BOOL *stop) { pill.chosen = (NSInteger)index == chosenIndex; }];
}

- (void)setUnderlined:(BOOL)underlined {
    _underlined = underlined;
    for (LWChoicePill *pill in _pills) pill.underlined = underlined;
    [self setFrameSize:self.intrinsicContentSize];
}

- (void)setIcons:(NSArray<NSImage *> *)icons {
    _icons = [icons copy];
    [_pills enumerateObjectsUsingBlock:^(LWChoicePill *pill, NSUInteger index, BOOL *stop) {
        pill.icon = index < icons.count ? icons[index] : nil;
    }];
    [self setFrameSize:self.intrinsicContentSize];
    [self showHints];
}

- (void)setPictures:(NSArray<NSImage *> *)pictures {
    _pictures = [pictures copy];
    [_pills enumerateObjectsUsingBlock:^(LWChoicePill *pill, NSUInteger index, BOOL *stop) {
        pill.picture = index < pictures.count ? pictures[index] : nil;
        [pill redraw];
    }];
    [self setFrameSize:self.intrinsicContentSize];
}

/// A picture may show the accent color of the Mac, which can change whilst it is seen.
- (void)redrawPictures {
    for (LWChoicePill *pill in _pills) if (pill.picture) [pill redraw];
}

- (void)setHints:(NSArray<NSString *> *)hints {
    _hints = [hints copy];
    [self showHints];
}

- (void)showHints {
    [_pills enumerateObjectsUsingBlock:^(LWChoicePill *pill, NSUInteger index, BOOL *stop) {
        pill.toolTip = index < self.hints.count ? self.hints[index] : pill.icon ? pill.title : nil;
    }];
}

- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled;
    self.accessibilityEnabled = enabled;
    for (LWChoicePill *pill in _pills) pill.enabled = enabled;
}

// MARK: - Rows

/// Walks along the rows and tells the place of each pill. Answers with the size of all.
- (NSSize)walkWithWidth:(CGFloat)width place:(void (NS_NOESCAPE ^)(LWChoicePill *pill, NSRect frame))place {
    let height = _pills.count ? _pills.firstObject.rowHeight : LWPillHeight, gap = self.isUnderlined ? kWordGap - 2 * LWChoiceReach : kGap;
    var x = 0.0, y = 0.0, right = 0.0;
    for (LWChoicePill *pill in _pills) {
        let size = NSMakeSize(MIN(width, pill.intrinsicContentSize.width), height);
        if (x > 0 && x + size.width > width) {
            x = 0;
            y += height + kGap;
        }
        place(pill, NSMakeRect(x, y, size.width, size.height));
        right = MAX(right, x + size.width);
        x += size.width + gap;
    }
    return NSMakeSize(right, y + height);
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return [self walkWithWidth:width place:^(LWChoicePill *pill, NSRect frame) {}].height;
}

- (NSSize)intrinsicContentSize { return [self walkWithWidth:CGFLOAT_MAX place:^(LWChoicePill *pill, NSRect frame) {}]; }

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self walkWithWidth:size.width place:^(LWChoicePill *pill, NSRect frame) { pill.frame = frame; }];
}

@end
