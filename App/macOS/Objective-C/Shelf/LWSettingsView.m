//
//  LWSettingsView.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWSettingsView.h"
#import "LWShelfLettering.h"
#import "LWShelfMotion.h"
#import "LWShelfPictures.h"
#import "Macros.h"
#import "LWSpineView.h"
#import "NSColor+Shelf.h"

const CGFloat LWSettingsSpineWidth = 44;

static const CGFloat kNameTop = 30, kBadgeGap = 6;
static const NSTimeInterval kGlideTime = 0.5, kFadeIn = 0.4, kFadeDelay = 0.12, kFadeOut = 0.2, kAppearanceTime = 0.5;
/// How much brighter a spine is below the pointer.
static const float kLit = 0.08F;

@implementation LWSettingsSection

- (instancetype)initWithName:(NSString *)name color:(NSColor *)color ink:(NSColor *)ink makePage:(NSView<LWSettingsContent> *(^)(void))makePage {
    if (!(self = [super init])) return nil;

    _name = [name copy];
    _color = color;
    _ink = ink;
    _makePage = [makePage copy];
    return self;
}

@end

/// A section: its spine, and its page whilst it is open.
@interface LWSettingsSpine : NSView <LWShortcutRoom>
@property (nonatomic, readonly) LWSettingsSection *section;
@property (nonatomic, readonly) LWShelfHotspot *hotspot;
@property (nonatomic, readonly, nullable) NSView<LWSettingsContent> *page;
@end

@implementation LWSettingsSpine {
    CALayer *_spine, *_name, *_light;
    CGFloat _paintedHeight, _paintedScale;
    BOOL _isOpen;
}

- (instancetype)initWithSection:(LWSettingsSection *)section {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _section = section;
    self.wantsLayer = YES;
    self.layer.masksToBounds = YES;
    _spine = CALayer.layer;
    _name = CALayer.layer;
    _light = CALayer.layer;
    _light.backgroundColor = NSColor.whiteColor.CGColor;
    _light.opacity = 0;
    [_spine addSublayer:_name];
    [_spine addSublayer:_light];
    [self.layer addSublayer:_spine];

    let light = _light;
    _hotspot = LWShelfHotspot.new;
    _hotspot.accessibilityLabel = section.name;
    _hotspot.accessibilityExpanded = NO;
    _hotspot.look = ^(BOOL over, BOOL down) { LWShelfFade(light, over ? kLit : 0, LWShelfFadeTime, 0); };
    [self addSubview:_hotspot];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (CGRect)freeRoom {
    let top = CGRectGetMaxY(_name.frame) + kBadgeGap;
    return CGRectMake(0, top, LWSettingsSpineWidth, MAX(0, NSHeight(self.bounds) - LWSpineBadgeFoot - top));
}

- (void)openAnimated:(BOOL)isAnimated {
    [self removePage];
    _isOpen = YES;
    _page = self.section.makePage();
    if (self.section.alwaysDark) _page.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    _page.wantsLayer = YES;
    _page.frame = self.bounds;
    [self addSubview:_page];
    _hotspot.accessibilityExpanded = YES;
    _hotspot.hidden = YES;
    LWShelfFade(_spine, 0, isAnimated ? kFadeOut : 0, 0);
    if (isAnimated) {
        _page.layer.opacity = 0;
        LWShelfFade(_page.layer, 1, kFadeIn, kFadeDelay);
    }
}

- (void)closeAnimated:(BOOL)isAnimated {
    _isOpen = NO;
    _hotspot.accessibilityExpanded = NO;
    _hotspot.hidden = NO;
    LWShelfFade(_page.layer, 0, isAnimated ? kFadeOut : 0, 0);
    LWShelfFade(_spine, 1, isAnimated ? kFadeOut : 0, 0);
}

- (void)removePage {
    if (_isOpen) return;

    [_page removeFromSuperview];
    _page = nil;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    LWShelfAtOnce(^{
        self->_spine.frame = CGRectMake(0, 0, LWSettingsSpineWidth, size.height);
        self->_light.frame = self->_spine.bounds;
    });
    _hotspot.frame = NSMakeRect(0, 0, LWSettingsSpineWidth, size.height);
    if (_isOpen) _page.frame = self.bounds;
    [self paintIfNeeded];
}

- (void)paintIfNeeded {
    let scale = self.window.backingScaleFactor, height = NSHeight(self.bounds);
    if (scale <= 0 || height <= 0 || (height == _paintedHeight && scale == _paintedScale)) return;

    _paintedHeight = height;
    _paintedScale = scale;
    [self markEdge];
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{
        LWShelfAtOnce(^{
            self.layer.backgroundColor = (self.section.alwaysDark ? self.section.color : NSColor.shelfSheetColor).CGColor;
            self->_spine.contents = [LWShelfPictures spineWithSize:CGSizeMake(LWSettingsSpineWidth, height) color:self.section.color scale:scale];
            id name = [LWShelfPictures lineWithText:self.section.name font:[NSFont systemFontOfSize:17 weight:LWShelfStrongWeight] tracking:0
                                              color:self.section.ink upright:YES limit:height - 2 * kNameTop scale:scale];
            let size = [LWShelfPictures sizeOfPicture:name scale:scale];
            self->_name.contents = name;
            self->_name.frame = CGRectMake(round((LWSettingsSpineWidth - size.width) / 2 * scale) / scale, kNameTop, size.width, size.height);
        });
    }];
}

- (void)markEdge {
    [self.effectiveAppearance performAsCurrentDrawingAppearance:^{ [NSColor markShelfEdgeOf:self->_spine color:self.section.ink]; }];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self paintIfNeeded];
}

- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    [self paintIfNeeded];
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    if (_paintedHeight <= 0) return;

    LWShelfDissolve(self.layer, kAppearanceTime);
    _paintedHeight = 0;
    [self paintIfNeeded];
}

@end

@implementation LWSettingsView {
    NSArray<LWSettingsSpine *> *_sections;
    /// Counts the motions, so the end of a replaced one changes nothing.
    NSUInteger _motion;
}

- (instancetype)initWithSections:(NSArray<LWSettingsSection *> *)sections openIndex:(NSUInteger)index {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    _openIndex = index;
    _prefersNoMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    self.wantsLayer = YES;
    self.layer.masksToBounds = YES;

    @weakify(self);
    let spines = [NSMutableArray<LWSettingsSpine *> new];
    for (LWSettingsSection *section in sections) {
        let spine = [[LWSettingsSpine alloc] initWithSection:section];
        let position = spines.count;
        spine.hotspot.action = ^{
            @strongify(self);
            [self openSectionAtIndex:position];
        };
        // A later one lies above the one before and covers it by gliding.
        [self addSubview:spine];
        [spines addObject:spine];
    }
    _sections = spines;
    [_sections[index] openAnimated:NO];

    [NSWorkspace.sharedWorkspace.notificationCenter addObserver:self selector:@selector(displayOptionsDidChange)
                                                           name:NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification object:nil];
    return self;
}

- (void)dealloc { [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self]; }

- (void)displayOptionsDidChange {
    self.prefersNoMotion = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    for (LWSettingsSpine *spine in _sections) [spine markEdge];
}

- (BOOL)isFlipped { return YES; }
- (NSArray<NSView<LWShortcutRoom> *> *)rooms { return _sections; }
- (NSArray<LWShelfHotspot *> *)spines { return [_sections valueForKey:@"hotspot"]; }
- (NSView<LWSettingsContent> *)page { return _sections[self.openIndex].page; }

/// A click beside the controls belongs to the settings. Further up it would close the sheet.
- (void)mouseDown:(NSEvent *)event {}

- (void)openSectionAtIndex:(NSUInteger)index {
    if (index == self.openIndex) return;

    let isAnimated = self.window != nil;
    let glides = isAnimated && !self.prefersNoMotion;
    if (isAnimated && !glides) LWShelfDissolve(self.layer, LWShelfFadeTime);

    let left = _sections[self.openIndex];
    _openIndex = index;
    let now = [NSMutableArray<NSNumber *> new];
    for (LWSettingsSpine *spine in _sections) [now addObject:@(LWShelfSeenX(spine.layer))];
    [left closeAnimated:glides];
    // It keeps its width until its neighbor has covered it.
    [self arrangeKeeping:glides ? left : nil];
    [_sections[index] openAnimated:glides];

    let motion = ++_motion;
    if (glides) {
        [_sections enumerateObjectsUsingBlock:^(LWSettingsSpine *spine, NSUInteger i, BOOL *stop) {
            LWShelfGlideFor(spine.layer, now[i].doubleValue, kGlideTime);
        }];
        @weakify(self);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kGlideTime * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @strongify(self);
            if (self && motion == self->_motion) [self settle];
        });
    }
    else [self settle];

    [self.window makeFirstResponder:self.page.heading];
    NSAccessibilityPostNotificationWithUserInfo(self.page.heading, NSAccessibilityFocusedUIElementChangedNotification, nil);
    if (self.window) NSAccessibilityPostNotificationWithUserInfo(self.window, NSAccessibilityLayoutChangedNotification, @{NSAccessibilityUIElementsKey: @[self.page.heading]});
    if (self.didOpen) self.didOpen(index);
}

- (void)settle {
    for (LWSettingsSpine *spine in _sections) {
        [spine removePage];
        [spine.hotspot refreshPointer];
    }
    [self arrangeKeeping:nil];
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self arrangeKeeping:nil];
}

/// Gives every section its place. `wide` closes and still needs the width of its page.
- (void)arrangeKeeping:(LWSettingsSpine *)wide {
    let open = MAX(LWSettingsSpineWidth, NSWidth(self.bounds) - (_sections.count - 1) * LWSettingsSpineWidth);
    var x = 0.0;
    for (LWSettingsSpine *spine in _sections) {
        let isOpen = spine == _sections[self.openIndex];
        spine.frame = NSMakeRect(x, 0, isOpen || spine == wide ? open : LWSettingsSpineWidth, NSHeight(self.bounds));
        x += isOpen ? open : LWSettingsSpineWidth;
    }
}

@end
