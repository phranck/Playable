//
//  LWEpisodeText.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWEpisodeText.h"
#import "LWEpisode.h"
#import "LWShelfHotspot.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

static const CGFloat kLetters = 16, kLineHeight = 24;
/// The smallest edge of an area somebody can press.
static const CGFloat kReach = 28;

/// Covers a link, which may run over several lines.
@interface LWEpisodeTextLink : LWShelfHotspot
/// The parts of the lines it stands on, inside itself.
@property (nonatomic, copy) NSArray<NSValue *> *parts;
@end

@implementation LWEpisodeTextLink

- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityLinkRole; }

- (NSView *)hitTest:(NSPoint)point {
    let inside = [self convertPoint:point fromView:self.superview];
    for (NSValue *part in self.parts) if (NSPointInRect(inside, part.rectValue)) return [super hitTest:point];
    return nil;
}

@end

/// The text itself for VoiceOver, which would not look for links inside of a text.
@interface LWEpisodeTextVoice : NSView
@end

@implementation LWEpisodeTextVoice
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

@implementation LWEpisodeText {
    NSTextStorage *_storage;
    NSLayoutManager *_lines;
    NSTextContainer *_room;
    /// Where each link stands in the text, and its area.
    NSArray<NSValue *> *_ranges;
    NSArray<LWEpisodeTextLink *> *_areas;
    LWEpisodeTextVoice *_voice;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.wantsLayer = YES;
    _storage = NSTextStorage.new;
    _lines = NSLayoutManager.new;
    _room = [[NSTextContainer alloc] initWithSize:NSZeroSize];
    _room.lineFragmentPadding = 0;
    [_lines addTextContainer:_room];
    [_storage addLayoutManager:_lines];
    _ranges = @[];
    _areas = @[];
    _voice = [LWEpisodeTextVoice new];
    _voice.accessibilityElement = YES;
    _voice.accessibilityRole = NSAccessibilityStaticTextRole;
    [self addSubview:_voice];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (NSArray *)accessibilityChildren { return NSAccessibilityUnignoredChildren(self.subviews); }

// MARK: - Links

static BOOL IsWebAddress(NSURL *address) { return [@[@"http", @"https"] containsObject:address.scheme.lowercaseString ?: @""]; }

- (void)showText:(NSString *)text links:(NSArray<LWEpisodeLink *> *)links {
    let whole = [NSMutableString stringWithString:text];
    let ranges = [NSMutableArray<NSValue *> new];
    let addresses = [NSMutableArray<NSURL *> new];
    let taken = [NSMutableIndexSet new];
    void (^add)(NSRange, NSURL *) = ^(NSRange range, NSURL *address) {
        [ranges addObject:[NSValue valueWithRange:range]];
        [addresses addObject:address];
        [taken addIndexesInRange:range];
    };

    let missing = [NSMutableArray<LWEpisodeLink *> new];
    var from = 0UL;
    for (LWEpisodeLink *link in links) {
        if (!IsWebAddress(link.address)) continue;
        let range = link.title.length ? [text rangeOfString:link.title options:NSLiteralSearch range:NSMakeRange(from, text.length - from)] : NSMakeRange(NSNotFound, 0);
        if (range.location == NSNotFound) {
            [missing addObject:link];
            continue;
        }
        add(range, link.address);
        from = NSMaxRange(range);
    }
    let detector = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil];
    [detector enumerateMatchesInString:text options:0 range:NSMakeRange(0, text.length) usingBlock:^(NSTextCheckingResult *found, NSMatchingFlags flags, BOOL *stop) {
        if (found.URL && IsWebAddress(found.URL) && ![taken intersectsIndexesInRange:found.range]) add(found.range, found.URL);
    }];
    for (LWEpisodeLink *link in missing) {
        [whole appendString:link == missing.firstObject && whole.length ? @"\n\n" : whole.length ? @"\n" : @""];
        add(NSMakeRange(whole.length, link.title.length), link.address);
        [whole appendString:link.title];
    }

    let style = NSMutableParagraphStyle.new;
    style.minimumLineHeight = style.maximumLineHeight = kLineHeight;
    let shown = [[NSMutableAttributedString alloc] initWithString:whole attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:kLetters], NSForegroundColorAttributeName: NSColor.shelfTextColor, NSParagraphStyleAttributeName: style
    }];
    for (NSValue *range in ranges) [shown addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:range.rangeValue];
    [_storage setAttributedString:shown];
    _voice.accessibilityValue = whole;
    _voice.accessibilityElement = whole.length > 0;
    [self makeAreasFor:addresses at:ranges in:whole];
    self.needsDisplay = YES;
}

- (void)makeAreasFor:(NSArray<NSURL *> *)addresses at:(NSArray<NSValue *> *)ranges in:(NSString *)text {
    for (LWEpisodeTextLink *area in _areas) [area removeFromSuperview];
    // The keyboard goes through them as they stand in the text.
    let sorted = [NSMutableArray<NSNumber *> new];
    for (NSUInteger i = 0; i < ranges.count; i++) [sorted addObject:@(i)];
    [sorted sortUsingComparator:^NSComparisonResult(NSNumber *one, NSNumber *other) {
        return [@(ranges[one.unsignedIntegerValue].rangeValue.location) compare:@(ranges[other.unsignedIntegerValue].rangeValue.location)];
    }];

    let places = [NSMutableArray<NSValue *> new];
    let areas = [NSMutableArray<LWEpisodeTextLink *> new];
    for (NSNumber *index in sorted) {
        let range = ranges[index.unsignedIntegerValue];
        let address = addresses[index.unsignedIntegerValue];
        let area = [[LWEpisodeTextLink alloc] initWithFrame:NSZeroRect];
        area.accessibilityLabel = [text substringWithRange:range.rangeValue];
        area.toolTip = area.accessibilityHelp = address.absoluteString;
        @weakify(self);
        area.action = ^{
            @strongify(self);
            if (self.openLink) self.openLink(address);
            else [NSWorkspace.sharedWorkspace openURL:address];
        };
        [self addSubview:area];
        [places addObject:range];
        [areas addObject:area];
    }
    _ranges = places;
    _areas = areas;
}

// MARK: - Places

- (CGFloat)heightForWidth:(CGFloat)width {
    if (!_storage.length) return 0;
    _room.size = NSMakeSize(width, CGFLOAT_MAX);
    [_lines ensureLayoutForTextContainer:_room];
    return ceil(NSMaxY([_lines usedRectForTextContainer:_room]));
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    _voice.frame = self.bounds;
    if (size.width <= 0) return;

    [self heightForWidth:size.width];
    for (NSUInteger i = 0; i < _areas.count; i++) {
        let parts = [NSMutableArray<NSValue *> new];
        let glyphs = [_lines glyphRangeForCharacterRange:_ranges[i].rangeValue actualCharacterRange:NULL];
        __block NSRect all = NSZeroRect;
        [_lines enumerateEnclosingRectsForGlyphRange:glyphs withinSelectedGlyphRange:NSMakeRange(NSNotFound, 0) inTextContainer:_room usingBlock:^(NSRect part, BOOL *stop) {
            let reach = NSInsetRect(part, MIN(0, (NSWidth(part) - kReach) / 2), MIN(0, (NSHeight(part) - kReach) / 2));
            [parts addObject:[NSValue valueWithRect:reach]];
            all = NSUnionRect(all, reach);
        }];
        let area = _areas[i];
        area.frame = all;
        area.layer.cornerRadius = 6;
        let inside = [NSMutableArray<NSValue *> new];
        for (NSValue *part in parts) [inside addObject:[NSValue valueWithRect:NSOffsetRect(part.rectValue, -NSMinX(all), -NSMinY(all))]];
        area.parts = inside;
    }
    self.needsDisplay = YES;
}

- (void)viewDidChangeEffectiveAppearance {
    [super viewDidChangeEffectiveAppearance];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    [_lines drawGlyphsForGlyphRange:[_lines glyphRangeForBoundingRect:dirtyRect inTextContainer:_room] atPoint:NSZeroPoint];
}

@end
