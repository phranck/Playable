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
/// How many letters are set at once. That fills more than a window, and a piece ends with its paragraph.
static const NSUInteger kPieceLength = 3000;
/// How many links are looked for in the first piece. They stand in the order of the text, so it has no later ones.
static const NSUInteger kFirstLinks = 200;
/// The time between two pieces in seconds, which belongs to everything else on the screen.
static const NSTimeInterval kPieceInterval = 0.02;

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

static BOOL IsWebAddress(NSURL *address) { return [@[@"http", @"https"] containsObject:address.scheme.lowercaseString ?: @""]; }

/// The first line break from a place on, or the end of the text.
static NSUInteger LineBreakIn(NSString *text, NSUInteger from) {
    return MIN([text rangeOfString:@"\n" options:NSLiteralSearch range:NSMakeRange(from, text.length - from)].location, text.length);
}

/// Where the piece that begins at a place ends.
static NSUInteger EndOfPiece(NSString *text, NSUInteger start) {
    return text.length - start <= kPieceLength ? text.length : LineBreakIn(text, start + kPieceLength);
}

/// A stretch of the text with its links, still without any view.
@interface LWEpisodeTextStretch : NSObject
@property (nonatomic, copy) NSString *text;
/// Where each link stands in it, in this order, and where it leads.
@property (nonatomic, copy) NSArray<NSValue *> *ranges;
@property (nonatomic, copy) NSArray<NSURL *> *addresses;
@end

@implementation LWEpisodeTextStretch

/**
 Finds the links of a text. Safe on any thread.

 @param text    The text.
 @param links   The links in their order, all of them to the web.
 @param limit   How many of them are looked for.
 @param missing Receives those that are not in it. Without it they are added below the text.
 */
+ (instancetype)stretchOf:(NSString *)text links:(NSArray<LWEpisodeLink *> *)links limit:(NSUInteger)limit missing:(nullable NSMutableArray<LWEpisodeLink *> *)missing {
    let whole = [NSMutableString stringWithString:text];
    let found = [NSMutableDictionary<NSValue *, NSURL *> new];
    let taken = [NSMutableIndexSet new];
    void (^add)(NSRange, NSURL *) = ^(NSRange range, NSURL *address) {
        found[[NSValue valueWithRange:range]] = address;
        [taken addIndexesInRange:range];
    };

    let others = missing ?: [NSMutableArray<LWEpisodeLink *> new];
    var from = 0UL;
    for (NSUInteger i = 0; i < links.count; i++) {
        let link = links[i];
        let range = i < limit && link.title.length ? [text rangeOfString:link.title options:NSLiteralSearch range:NSMakeRange(from, text.length - from)] : NSMakeRange(NSNotFound, 0);
        if (range.location == NSNotFound) {
            [others addObject:link];
            continue;
        }
        add(range, link.address);
        from = NSMaxRange(range);
    }
    let detector = [NSDataDetector dataDetectorWithTypes:NSTextCheckingTypeLink error:nil];
    [detector enumerateMatchesInString:text options:0 range:NSMakeRange(0, text.length) usingBlock:^(NSTextCheckingResult *match, NSMatchingFlags flags, BOOL *stop) {
        if (match.URL && IsWebAddress(match.URL) && ![taken intersectsIndexesInRange:match.range]) add(match.range, match.URL);
    }];
    for (LWEpisodeLink *link in missing ? @[] : others) {
        [whole appendString:link == others.firstObject && whole.length ? @"\n\n" : whole.length ? @"\n" : @""];
        add(NSMakeRange(whole.length, link.title.length), link.address);
        [whole appendString:link.title];
    }

    let stretch = [self new];
    stretch.text = whole;
    // The keyboard goes through them as they stand in the text.
    stretch.ranges = [found.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSValue *one, NSValue *other) {
        return [@(one.rangeValue.location) compare:@(other.rangeValue.location)];
    }];
    stretch.addresses = [found objectsForKeys:stretch.ranges notFoundMarker:NSNull.null];
    return stretch;
}

/// Cuts it at line breaks, which then are left out because every piece begins a line anyway.
- (NSArray<LWEpisodeTextStretch *> *)pieces {
    let pieces = [NSMutableArray<LWEpisodeTextStretch *> new];
    var link = 0UL;
    for (NSUInteger start = 0, end = 0; start < self.text.length; start = end + 1) {
        let ranges = [NSMutableArray<NSValue *> new];
        let first = link;
        end = EndOfPiece(self.text, start);
        for (; link < self.ranges.count && self.ranges[link].rangeValue.location < end; link++) {
            let range = self.ranges[link].rangeValue;
            [ranges addObject:[NSValue valueWithRange:NSMakeRange(range.location - start, range.length)]];
            // The title of a link may contain the line break itself.
            if (NSMaxRange(range) > end) end = LineBreakIn(self.text, NSMaxRange(range));
        }
        let piece = [LWEpisodeTextStretch new];
        piece.text = [self.text substringWithRange:NSMakeRange(start, end - start)];
        piece.ranges = ranges;
        piece.addresses = [self.addresses subarrayWithRange:NSMakeRange(first, link - first)];
        [pieces addObject:piece];
    }
    return pieces;
}

@end

/// A piece of the text on the screen.
@interface LWEpisodeTextPiece : NSView
/// @param stretch What it shows.
/// @param open    Called with the address of a link.
- (instancetype)initWithStretch:(LWEpisodeTextStretch *)stretch open:(void (^)(NSURL *address))open;
/// Breaks the lines for a width in points and returns the height they need.
- (CGFloat)heightForWidth:(CGFloat)width;
@end

@implementation LWEpisodeTextPiece {
    NSTextStorage *_storage;
    NSLayoutManager *_lines;
    NSTextContainer *_room;
    NSArray<NSValue *> *_ranges;
    NSArray<LWEpisodeTextLink *> *_areas;
    /// The width the areas were placed for.
    CGFloat _width;
}

- (instancetype)initWithStretch:(LWEpisodeTextStretch *)stretch open:(void (^)(NSURL *))open {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;

    self.wantsLayer = YES;
    let style = NSMutableParagraphStyle.new;
    style.minimumLineHeight = style.maximumLineHeight = kLineHeight;
    _storage = [[NSTextStorage alloc] initWithString:stretch.text attributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:kLetters], NSForegroundColorAttributeName: NSColor.shelfTextColor, NSParagraphStyleAttributeName: style
    }];
    _lines = NSLayoutManager.new;
    _room = [[NSTextContainer alloc] initWithSize:NSZeroSize];
    _room.lineFragmentPadding = 0;
    [_lines addTextContainer:_room];
    [_storage addLayoutManager:_lines];
    _ranges = stretch.ranges;
    let areas = [NSMutableArray<LWEpisodeTextLink *> new];
    for (NSUInteger i = 0; i < _ranges.count; i++) {
        let range = _ranges[i].rangeValue;
        let address = stretch.addresses[i];
        [_storage addAttribute:NSUnderlineStyleAttributeName value:@(NSUnderlineStyleSingle) range:range];
        let area = [[LWEpisodeTextLink alloc] initWithFrame:NSZeroRect];
        area.accessibilityLabel = [stretch.text substringWithRange:range];
        area.toolTip = area.accessibilityHelp = address.absoluteString;
        area.action = ^{ open(address); };
        [self addSubview:area];
        [areas addObject:area];
    }
    _areas = areas;
    return self;
}

- (BOOL)isFlipped { return YES; }

- (CGFloat)heightForWidth:(CGFloat)width {
    if (_room.size.width != width) _room.size = NSMakeSize(width, CGFLOAT_MAX);
    [_lines ensureLayoutForTextContainer:_room];
    return ceil(NSMaxY([_lines usedRectForTextContainer:_room]));
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    if (size.width <= 0 || size.width == _width) return;

    _width = size.width;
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

@implementation LWEpisodeText {
    NSArray<LWEpisodeTextPiece *> *_pieces;
    LWEpisodeTextVoice *_voice;
    /// Tells the text that is shown from those before it.
    NSUInteger _turn;
}

- (instancetype)initWithFrame:(NSRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;

    self.wantsLayer = YES;
    _whole = YES;
    _pieces = @[];
    _voice = [LWEpisodeTextVoice new];
    _voice.accessibilityElement = NO;
    _voice.accessibilityRole = NSAccessibilityStaticTextRole;
    [self addSubview:_voice];
    return self;
}

- (BOOL)isFlipped { return YES; }
- (NSArray *)accessibilityChildren { return NSAccessibilityUnignoredChildren(self.subviews); }

// MARK: - The text

- (void)showText:(NSString *)text links:(NSArray<LWEpisodeLink *> *)links {
    let turn = ++_turn;
    for (LWEpisodeTextPiece *piece in _pieces) [piece removeFromSuperview];
    _pieces = @[];
    let known = [links filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(LWEpisodeLink *link, NSDictionary *bindings) { return IsWebAddress(link.address); }]];
    let end = EndOfPiece(text, 0);
    _whole = end == text.length;
    if (_whole) {
        let stretch = [LWEpisodeTextStretch stretchOf:text links:known limit:NSUIntegerMax missing:nil];
        [self speak:stretch.text];
        for (LWEpisodeTextStretch *piece in stretch.pieces) [self add:piece];
        return [self placePieces];
    }

    // The first piece fills the window at once. Everything else is prepared away from the main thread.
    let later = [NSMutableArray<LWEpisodeLink *> new];
    let start = [LWEpisodeTextStretch stretchOf:[text substringToIndex:end] links:known limit:kFirstLinks missing:later];
    [self speak:text];
    [self add:start];
    [self placePieces];
    @weakify(self);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        let rest = [LWEpisodeTextStretch stretchOf:[text substringFromIndex:end + 1] links:later limit:NSUIntegerMax missing:nil];
        let pieces = rest.pieces;
        dispatch_async(dispatch_get_main_queue(), ^{
            @strongify(self);
            if (!self || turn != self->_turn) return;
            [self speak:[NSString stringWithFormat:@"%@\n%@", start.text, rest.text]];
            [self addPieces:pieces from:0 turn:turn];
        });
    });
}

- (void)speak:(NSString *)text {
    _voice.accessibilityValue = text;
    _voice.accessibilityElement = text.length > 0;
}

/// Adds one piece and leaves the others for later.
- (void)addPieces:(NSArray<LWEpisodeTextStretch *> *)pieces from:(NSUInteger)index turn:(NSUInteger)turn {
    if (turn != _turn) return;
    if (index < pieces.count) [self add:pieces[index]];
    _whole = index + 1 >= pieces.count;
    [self placePieces];
    if (self.didGrow) self.didGrow();
    if (_whole) return;
    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPieceInterval * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @strongify(self);
        [self addPieces:pieces from:index + 1 turn:turn];
    });
}

- (void)add:(LWEpisodeTextStretch *)stretch {
    @weakify(self);
    let piece = [[LWEpisodeTextPiece alloc] initWithStretch:stretch open:^(NSURL *address) {
        @strongify(self);
        if (self.openLink) self.openLink(address);
        else [NSWorkspace.sharedWorkspace openURL:address];
    }];
    [self addSubview:piece];
    _pieces = [_pieces arrayByAddingObject:piece];
}

// MARK: - Places

- (CGFloat)heightForWidth:(CGFloat)width {
    var height = 0.0;
    for (LWEpisodeTextPiece *piece in _pieces) height += [piece heightForWidth:width];
    return height;
}

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    [self placePieces];
}

- (void)placePieces {
    _voice.frame = self.bounds;
    let width = NSWidth(self.bounds);
    if (width <= 0) return;
    var top = 0.0;
    for (LWEpisodeTextPiece *piece in _pieces) {
        let height = [piece heightForWidth:width];
        piece.frame = NSMakeRect(0, top, width, height);
        top += height;
    }
}

@end
