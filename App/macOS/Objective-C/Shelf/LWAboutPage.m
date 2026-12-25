//
//  LWAboutPage.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Carbon/Carbon.h>
#import "LWAboutPage.h"
#import "LWSettingsText.h"
#import "LWShelfHeading.h"
#import "LWShelfHotspot.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWSpineView.h"
#import "Macros.h"
#import "PlayableMac-Swift.h"

static const CGFloat kIconEdge = 104, kIconGap = 21;
/// What moves the slogan in line with the text below, in points.
static const CGFloat kSloganInset = 1;
/// Middles of the lines in points below the upper edge.
static const CGFloat kNameMiddle = 75, kVersionMiddle = 112, kSloganMiddle = 172, kTabsMiddle = 220;
static const CGFloat kTabHeight = 30, kTabGap = 20, kTabLine = 2;
static const CGFloat kTextTop = 246, kFadeTop = 18, kFadeBottom = 60, kCopyrightMiddle = 24, kTextBottom = 44;
static const CGFloat kIndent = 20;

/// White, or a weaker white that becomes strong with "Increase contrast" of macOS.
static NSColor *White(CGFloat strength) {
    let isStrong = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldIncreaseContrast;
    return [NSColor colorWithSRGBRed:1 green:1 blue:1 alpha:isStrong ? 1 : strength];
}

// MARK: - Tabs

/// The name of a part with a line below it whilst the part can be read.
@interface LWAboutTab : LWShelfHotspot
@property (nonatomic) BOOL chosen;
@end

@implementation LWAboutTab {
    NSString *_name;
    LWShelfLettering *_plain, *_strong;
}

- (instancetype)initWithName:(NSString *)name {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _name = [name copy];
    _plain = [[LWShelfLettering alloc] initWithText:name font:[NSFont systemFontOfSize:15] limit:CGFLOAT_MAX];
    _strong = [[LWShelfLettering alloc] initWithText:name font:[NSFont systemFontOfSize:15 weight:LWShelfStrongWeight] limit:CGFLOAT_MAX];
    self.accessibilityLabel = name;
    // The stronger letters are wider, and nothing may move when they appear.
    [self setFrameSize:NSMakeSize(ceil(_strong.width), kTabHeight)];
    @weakify(self);
    self.look = ^(BOOL over, BOOL down) {
        @strongify(self);
        self.needsDisplay = YES;
    };
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setChosen:(BOOL)chosen {
    _chosen = chosen;
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    let isBright = self.chosen || self.isOver;
    [(self.chosen ? _strong : _plain) drawAtLeft:0 middle:NSMidY(self.bounds) color:isBright ? NSColor.whiteColor : White(0.65)];
    if (!self.chosen) return;

    [NSColor.whiteColor setFill];
    NSRectFill(NSMakeRect(0, NSHeight(self.bounds) - kTabLine, NSWidth(self.bounds), kTabLine));
}

- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityRadioButtonRole; }
- (NSAccessibilitySubrole)accessibilitySubrole { return NSAccessibilityTabButtonSubrole; }
- (id)accessibilityValue { return @(self.chosen); }

@end

// MARK: - Text

/// A text to read. The tabulator key goes from link to link, and Return opens the marked one.
@interface LWAboutText : NSTextView
@end

@implementation LWAboutText

/// The next link after or before the marked one.
- (NSRange)linkForward:(BOOL)isForward {
    let marked = self.selectedRange;
    let hasMark = marked.length > 0;
    __block var found = NSMakeRange(NSNotFound, 0);
    [self.textStorage enumerateAttribute:NSLinkAttributeName inRange:NSMakeRange(0, self.textStorage.length)
                                 options:isForward ? 0 : NSAttributedStringEnumerationReverse
                              usingBlock:^(id link, NSRange range, BOOL *stop) {
        if (!link || (hasMark && (isForward ? range.location < NSMaxRange(marked) : NSMaxRange(range) > marked.location))) return;
        found = range;
        *stop = YES;
    }];
    return found;
}

- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == kVK_Tab) {
        let isForward = !(event.modifierFlags & NSEventModifierFlagShift);
        let link = [self linkForward:isForward];
        if (link.location != NSNotFound) {
            self.selectedRange = link;
            [self scrollRangeToVisible:link];
            NSAccessibilityPostNotification(self, NSAccessibilitySelectedTextChangedNotification);
            return;
        }
        self.selectedRange = NSMakeRange(0, 0);
        if (isForward) [self.window selectNextKeyView:self];
        else [self.window selectPreviousKeyView:self];
        return;
    }
    if (event.keyCode == kVK_Return || event.keyCode == kVK_ANSI_KeypadEnter) {
        let marked = self.selectedRange;
        id link = marked.length ? [self.textStorage attribute:NSLinkAttributeName atIndex:marked.location effectiveRange:NULL] : nil;
        if (link) [self clickedOnLink:link atIndex:marked.location];
        return;
    }
    // Escape closes the page here like everywhere else in the shelf.
    if (event.keyCode == kVK_Escape) [self.nextResponder keyDown:event];
    else [super keyDown:event];
}

@end

/// The flipped ground of the text, with room for the faded edges.
@interface LWAboutGround : NSView
@end

@implementation LWAboutGround
- (BOOL)isFlipped { return YES; }
@end

// MARK: - Page

@implementation LWAboutPage {
    LWShelfHeading *_heading;
    NSArray<LWAboutTab *> *_tabs;
    LWAboutGround *_window, *_ground;
    NSScrollView *_scroller;
    LWAboutText *_text;
    CAGradientLayer *_edges;
    LWShelfLettering *_name, *_version, *_slogan, *_copyright;
    NSImage *_icon;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    let name = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleName"] ?: @"Playable";
    _icon = NSApp.applicationIconImage;
    _name = [[LWShelfLettering alloc] initWithText:name font:[NSFont systemFontOfSize:42 weight:NSFontWeightBold] limit:CGFLOAT_MAX];
    _version = [[LWShelfLettering alloc] initWithText:LWAboutTexts.versionLine font:[NSFont systemFontOfSize:15] limit:CGFLOAT_MAX];
    _slogan = [[LWShelfLettering alloc] initWithText:LWSettingsText(@"Never miss a live podcast again!")
                                                font:[NSFont systemFontOfSize:20 weight:LWShelfStrongWeight] limit:CGFLOAT_MAX];
    _copyright = [[LWShelfLettering alloc] initWithText:LWAboutTexts.copyright font:[NSFont systemFontOfSize:13] limit:CGFLOAT_MAX];

    // The painted lines above the tabs in one sentence.
    _heading = [[LWShelfHeading alloc] initWithText:[@[LWSettingsText(@"About Playable"), LWAboutTexts.versionLine,
                                                       LWSettingsText(@"Never miss a live podcast again!")] componentsJoinedByString:@". "]];
    [self addSubview:_heading];

    let tabs = [NSMutableArray<LWAboutTab *> new];
    for (NSString *title in @[LWSettingsText(@"Story"), LWSettingsText(@"Other projects"), LWSettingsText(@"Thanks")]) {
        let tab = [[LWAboutTab alloc] initWithName:title];
        let part = (LWAboutPart)tabs.count;
        @weakify(self);
        tab.action = ^{
            @strongify(self);
            self.part = part;
        };
        [self addSubview:tab];
        [tabs addObject:tab];
    }
    _tabs = tabs;

    _text = [[LWAboutText alloc] initWithFrame:NSZeroRect];
    _text.editable = NO;
    _text.selectable = YES;
    _text.drawsBackground = NO;
    _text.textContainerInset = NSZeroSize;
    _text.textContainer.lineFragmentPadding = 0;
    _text.linkTextAttributes = @{NSCursorAttributeName: NSCursor.pointingHandCursor};
    _ground = LWAboutGround.new;
    [_ground addSubview:_text];
    _scroller = NSScrollView.new;
    _scroller.drawsBackground = NO;
    _scroller.hasVerticalScroller = YES;
    _scroller.scrollerStyle = NSScrollerStyleOverlay;
    _scroller.automaticallyAdjustsContentInsets = NO;
    _scroller.documentView = _ground;
    _scroller.accessibilityLabel = LWSettingsText(@"About Playable");
    _window = LWAboutGround.new;
    _window.wantsLayer = YES;
    [_window addSubview:_scroller];
    [self addSubview:_window];
    _edges = CAGradientLayer.layer;
    _edges.colors = @[(id)NSColor.clearColor.CGColor, (id)NSColor.blackColor.CGColor, (id)NSColor.blackColor.CGColor, (id)NSColor.clearColor.CGColor];
    _window.layer.mask = _edges;

    self.part = LWAboutPartStory;
    return self;
}

- (BOOL)isFlipped { return YES; }
- (NSView *)heading { return _heading; }

- (void)setPart:(LWAboutPart)part {
    _part = part;
    [_tabs enumerateObjectsUsingBlock:^(LWAboutTab *tab, NSUInteger index, BOOL *stop) { tab.chosen = (LWAboutPart)index == part; }];
    if (self.window) LWShelfDissolve(_window.layer, LWShelfFadeTime);
    _text.selectedRange = NSMakeRange(0, 0);
    [_text.textStorage setAttributedString:part == LWAboutPartStory ? [self story]
                                                                    : [self list:part == LWAboutPartProjects ? LWAboutTexts.projects : LWAboutTexts.thanks]];
    _text.accessibilityLabel = _tabs[part].accessibilityLabel;
    [self arrange];
    [_ground scrollPoint:NSZeroPoint];
}

// MARK: - Texts

- (NSDictionary<NSAttributedStringKey, id> *)attributesWithSize:(CGFloat)size weight:(NSFontWeight)weight strength:(CGFloat)strength
                                                           after:(CGFloat)space indent:(CGFloat)indent {
    let font = [NSFont systemFontOfSize:size weight:weight];
    let style = NSMutableParagraphStyle.new;
    style.minimumLineHeight = style.maximumLineHeight = round(size * 1.55);
    style.paragraphSpacing = space;
    style.firstLineHeadIndent = style.headIndent = indent;
    return @{NSFontAttributeName: font, NSForegroundColorAttributeName: White(strength), NSParagraphStyleAttributeName: style};
}

/// Lines below everything that can be clicked.
- (void)underlineLinksIn:(NSMutableAttributedString *)text {
    [text enumerateAttribute:NSLinkAttributeName inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(id link, NSRange range, BOOL *stop) {
        if (link) [text addAttributes:@{NSUnderlineStyleAttributeName: @(NSUnderlineStyleSingle), NSUnderlineColorAttributeName: White(0.5)} range:range];
    }];
}

- (NSAttributedString *)story {
    let all = NSMutableAttributedString.new;
    let look = [self attributesWithSize:15.5 weight:NSFontWeightRegular strength:0.87 after:14 indent:0];
    for (NSAttributedString *paragraph in LWAboutTexts.story) {
        if (all.length) [all appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
        [all appendAttributedString:paragraph];
    }
    [all addAttributes:look range:NSMakeRange(0, all.length)];
    [self underlineLinksIn:all];
    return all;
}

- (NSAttributedString *)list:(NSArray<LWAboutEntry *> *)entries {
    let all = NSMutableAttributedString.new;
    for (LWAboutEntry *entry in entries) {
        let indent = entry.isNested ? kIndent : 0;
        let name = [[self attributesWithSize:15.5 weight:LWShelfStrongWeight strength:1 after:0 indent:indent] mutableCopy];
        if (all.length) [all appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
        let start = all.length;
        [all appendAttributedString:[[NSAttributedString alloc] initWithString:entry.name attributes:name]];
        if (entry.url) [all addAttribute:NSLinkAttributeName value:entry.url range:NSMakeRange(start, entry.name.length)];
        [all appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:name]];
        [all appendAttributedString:[[NSAttributedString alloc] initWithString:entry.detail
            attributes:[self attributesWithSize:14 weight:NSFontWeightRegular strength:0.75 after:14 indent:indent]]];
    }
    [self underlineLinksIn:all];
    return all;
}

// MARK: - Places

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self arrange];
    self.needsDisplay = YES;
}

- (void)arrange {
    let width = NSWidth(self.bounds), height = NSHeight(self.bounds), room = width - 2 * LWSpineSheetMargin;
    if (room <= 0 || height <= kTextTop + kTextBottom) return;

    _heading.frame = NSMakeRect(LWSpineSheetMargin, LWSpineSheetMargin, room, kSloganMiddle + 12 - LWSpineSheetMargin);
    var x = LWSpineSheetMargin;
    for (LWAboutTab *tab in _tabs) {
        [tab setFrameOrigin:NSMakePoint(x, kTabsMiddle - kTabHeight / 2)];
        x = NSMaxX(tab.frame) + kTabGap;
    }

    _window.frame = NSMakeRect(0, kTextTop, width, height - kTextTop - kTextBottom);
    _scroller.frame = _window.bounds;
    LWShelfAtOnce(^{
        self->_edges.frame = self->_window.layer.bounds;
        let tall = NSHeight(self->_window.bounds);
        self->_edges.locations = @[@0, @(kFadeTop / tall), @(1 - kFadeBottom / tall), @1];
    });

    _text.frame = NSMakeRect(LWSpineSheetMargin, kFadeTop, room, NSHeight(_text.frame));
    [_text.layoutManager ensureLayoutForTextContainer:_text.textContainer];
    let need = ceil(NSHeight([_text.layoutManager usedRectForTextContainer:_text.textContainer]));
    [_text setFrameSize:NSMakeSize(room, need)];
    _ground.frame = NSMakeRect(0, 0, width, MAX(kFadeTop + need + kFadeBottom, NSHeight(_window.bounds)));
}

- (void)drawRect:(NSRect)dirtyRect {
    let left = LWSpineSheetMargin, beside = left + kIconEdge + kIconGap;
    // The picture of an icon keeps a margin for its shadow.
    let margin = kIconEdge * 100 / 824;
    [_icon drawInRect:NSInsetRect(NSMakeRect(left, left, kIconEdge, kIconEdge), -margin, -margin)
             fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
    [_name drawAtLeft:beside middle:kNameMiddle color:NSColor.whiteColor];
    [_version drawAtLeft:beside middle:kVersionMiddle color:White(0.75)];
    [_slogan drawAtLeft:left + kSloganInset middle:kSloganMiddle color:NSColor.whiteColor];
    [_copyright drawAtLeft:left middle:NSHeight(self.bounds) - kCopyrightMiddle color:White(0.65)];
}

@end
