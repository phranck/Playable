//
//  LWChoiceControl.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWChoiceControl.h"
#import "LWPillButton.h"
#import "Macros.h"

static const CGFloat kGap = 6;

/// One word of a choice.
@interface LWChoicePill : LWPillButton
/// Moves the focus by a number of pills.
@property (nonatomic, copy, nullable) void (^step)(NSInteger step);
@end

@implementation LWChoicePill

- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (id)accessibilityValue { return @(self.isChosen); }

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

- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled;
    self.accessibilityEnabled = enabled;
    for (LWChoicePill *pill in _pills) pill.enabled = enabled;
}

// MARK: - Rows

/// Walks along the rows and tells the place of each pill. Answers with the size of all.
- (NSSize)walkWithWidth:(CGFloat)width place:(void (NS_NOESCAPE ^)(LWChoicePill *pill, NSRect frame))place {
    var x = 0.0, y = 0.0, right = 0.0;
    for (LWChoicePill *pill in _pills) {
        let size = NSMakeSize(MIN(width, pill.intrinsicContentSize.width), LWPillHeight);
        if (x > 0 && x + size.width > width) {
            x = 0;
            y += LWPillHeight + kGap;
        }
        place(pill, NSMakeRect(x, y, size.width, size.height));
        right = MAX(right, x + size.width);
        x += size.width + kGap;
    }
    return NSMakeSize(right, y + LWPillHeight);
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
