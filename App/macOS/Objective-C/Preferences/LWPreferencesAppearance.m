//
//  Created by Frank Gregor on 18/09/2026.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWPreferencesAppearance.h"
#import "NSAppearance+Playable.h"
#import "NSImage+Playable.h"
#import "NSTextField+Tools.h"
#import "NSUserDefaults+Playable.h"

static const CGFloat kThumbnailWidth  = 76.0;
static const CGFloat kThumbnailHeight = 48.0;

// The space between a thumbnail and the ring that marks it as chosen, so the ring reads as around it
// rather than as part of it.
static const CGFloat kSelectionRingInset = 3.0;
static const CGFloat kSelectionRingWidth = 3.0;

static const CGFloat kThumbnailCornerRadius = 6.0;

static const CGFloat kOptionSpacing = 12.0;
static const CGFloat kLabelSpacing  = 4.0;

// The covers drawn inside the window mock, which are what carries the colour the greyscale setting
// takes away. Three of them, because that is a row.
static const NSUInteger kMockCoverCount = 3;

// The player bar drawn in the third picker: how far it stands in from the sides, how much of the height
// it leaves above and below itself, and the two marks in it.
static const CGFloat kPlayerBarInset = 6.0;
static const CGFloat kPlayerBarVerticalShare = 0.3;
static const CGFloat kPlayerBarCoverInset = 2.0;
static const CGFloat kPlayerBarMarkHeight = 2.0;

// The cover lying at the left end of that bar, drawn at half the brightness of the colour it stands
// for. Three of these pictures give the bar the very colour the cover handed it, so a cover drawn in
// that colour is a cover nobody can find.
static const CGFloat kPlayerBarCoverBrightnessShare = 0.5;

// How far the two marks reach across the room between the cover and the end of the bar. The upper one
// stops well short of it, because the bar is a pill and a line drawn to its edge runs into the curve.
static const CGFloat kPlayerBarTopMarkShare = 0.78;
static const CGFloat kPlayerBarBottomMarkShare = 0.5;

// What stands in for a cover in that picture. Any colour would do, so it is one far enough from the
// usual accent colour that the dynamic thumbnail and the system one never look alike.
#define kSampleCoverHue        0.93
#define kSampleCoverSaturation 0.55
#define kSampleCoverColor [NSColor colorWithHue:kSampleCoverHue saturation:kSampleCoverSaturation brightness:0.62 alpha:1.0]


#pragma mark - LWPreferencesOption

/**
 One choice in a picker: a small picture of what Playable will look like, ringed whilst it is the chosen
 one, reporting a click.

 Subclasses draw the picture and nothing else. Everything around it is shared, which is what makes two
 pickers in this pane read as two of the same thing rather than as two designs.
 */
@interface LWPreferencesOption : NSView

/** What this option stands for, handed back when it is clicked. */
@property (nonatomic, assign) NSInteger value;

@property (nonatomic, assign, getter=isSelected) BOOL selected;
@property (nonatomic, copy) void (^selectionHandler)(NSInteger value);

+ (instancetype)optionWithValue:(NSInteger)value;

/**
 Where a subclass draws its picture.

 @param rect   The area inside the ring.
 @param radius The rounding that area is drawn with.
 */
- (void)drawThumbnailInRect:(NSRect)rect radius:(CGFloat)radius;

/**
 A desktop with a window on it, small enough to read as a picture of the app rather than as a control.

 Both pickers draw this, one to show the two appearances and one to show what an inactive window does
 to its covers.

 @param rect   Where to draw it.
 @param radius The rounding of the desktop behind it.
 @param dark   Whether to draw it in the dark appearance.
 @return Where the window itself ended up, so a caller can draw inside it.
 */
- (NSRect)drawWindowMockInRect:(NSRect)rect radius:(CGFloat)radius dark:(BOOL)dark;

/** Whether this pane is being drawn in the dark appearance at this moment. */
@property (nonatomic, readonly) BOOL drawsDark;

@end

@implementation LWPreferencesOption

+ (instancetype)optionWithValue:(NSInteger)value {
    let option = [[self alloc] initWithFrame:NSMakeRect(0, 0, kThumbnailWidth, kThumbnailHeight)];
    option.translatesAutoresizingMaskIntoConstraints = NO;
    option.value = value;

    [NSLayoutConstraint activateConstraints:@[
        [option.widthAnchor constraintEqualToConstant:kThumbnailWidth],
        [option.heightAnchor constraintEqualToConstant:kThumbnailHeight],
    ]];

    return option;
}

- (void)setSelected:(BOOL)selected {
    if (_selected == selected) {
        return;
    }

    _selected = selected;
    [self setNeedsDisplay:YES];
}

- (void)mouseUp:(NSEvent *)event {
    if (self.selectionHandler) {
        self.selectionHandler(self.value);
    }
}

// MARK: - Drawing

- (void)drawRect:(NSRect)dirtyRect {
    [self drawThumbnailInRect:NSInsetRect(self.bounds, kSelectionRingInset, kSelectionRingInset)
                       radius:kThumbnailCornerRadius];

    if (!self.isSelected) {
        return;
    }

    let ringRect = NSInsetRect(self.bounds, kSelectionRingWidth / 2, kSelectionRingWidth / 2);
    let ringRadius = kThumbnailCornerRadius + kSelectionRingInset;
    let ringPath = [NSBezierPath bezierPathWithRoundedRect:ringRect xRadius:ringRadius yRadius:ringRadius];
    ringPath.lineWidth = kSelectionRingWidth;
    [NSColor.controlAccentColor setStroke];
    [ringPath stroke];
}

- (void)drawThumbnailInRect:(NSRect)rect radius:(CGFloat)radius {
    // Drawn by subclasses.
}

- (NSRect)drawWindowMockInRect:(NSRect)rect radius:(CGFloat)radius dark:(BOOL)dark {
    let backgroundColor = (dark ? [NSColor colorWithWhite:0.16 alpha:1.0] : [NSColor colorWithWhite:0.90 alpha:1.0]);
    let windowColor     = (dark ? [NSColor colorWithWhite:0.26 alpha:1.0] : [NSColor colorWithWhite:1.00 alpha:1.0]);
    let barColor        = (dark ? [NSColor colorWithWhite:0.36 alpha:1.0] : [NSColor colorWithWhite:0.80 alpha:1.0]);

    let backgroundPath = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
    [backgroundColor setFill];
    [backgroundPath fill];

    // The window sits in the lower right of the desktop, the way the system's own picture shows it.
    let windowRect = NSOffsetRect(NSInsetRect(rect, NSWidth(rect) * 0.18, NSHeight(rect) * 0.22),
                                  0, -NSHeight(rect) * 0.06);
    let windowPath = [NSBezierPath bezierPathWithRoundedRect:windowRect xRadius:radius / 2 yRadius:radius / 2];
    [windowColor setFill];
    [windowPath fill];

    // The bar across its top, standing in for the title bar.
    let barRect = NSMakeRect(NSMinX(windowRect) + 3, NSMaxY(windowRect) - 6, NSWidth(windowRect) - 6, 3);
    let barPath = [NSBezierPath bezierPathWithRoundedRect:barRect xRadius:1.5 yRadius:1.5];
    [barColor setFill];
    [barPath fill];

    return windowRect;
}

- (BOOL)drawsDark {
    let matched = [self.effectiveAppearance bestMatchFromAppearancesWithNames:@[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]];

    return [matched isEqualToString:NSAppearanceNameDarkAqua];
}

@end


#pragma mark - LWAppearanceOption

/** One of the three appearances, drawn as the desktop it produces. */
@interface LWAppearanceOption : LWPreferencesOption
@end

@implementation LWAppearanceOption

- (void)drawThumbnailInRect:(NSRect)rect radius:(CGFloat)radius {
    // Auto is drawn as both halves of the same picture, which is what says it follows whatever macOS
    // is doing rather than being a third look of its own.
    switch ((LWApplicationAppearance)self.value) {
        case LWApplicationAppearanceLight:
            [self drawWindowMockInRect:rect radius:radius dark:NO];
            break;

        case LWApplicationAppearanceDark:
            [self drawWindowMockInRect:rect radius:radius dark:YES];
            break;

        case LWApplicationAppearanceAuto: {
            [NSGraphicsContext saveGraphicsState];
            [NSBezierPath clipRect:NSMakeRect(NSMinX(rect), NSMinY(rect), NSWidth(rect) / 2, NSHeight(rect))];
            [self drawWindowMockInRect:rect radius:radius dark:NO];
            [NSGraphicsContext restoreGraphicsState];

            [NSGraphicsContext saveGraphicsState];
            [NSBezierPath clipRect:NSMakeRect(NSMidX(rect), NSMinY(rect), NSWidth(rect) / 2, NSHeight(rect))];
            [self drawWindowMockInRect:rect radius:radius dark:YES];
            [NSGraphicsContext restoreGraphicsState];
            break;
        }
    }
}

@end


#pragma mark - LWDesaturationOption

/**
 What an inactive window looks like: the same window with a row of covers in it, in colour or in grey.

 The grey one is the coloured one put through the same conversion the window itself uses, so the
 picture shows what the setting does rather than an impression of it.
 */
@interface LWDesaturationOption : LWPreferencesOption
@end

@implementation LWDesaturationOption

- (void)drawThumbnailInRect:(NSRect)rect radius:(CGFloat)radius {
    let windowRect = [self drawWindowMockInRect:rect radius:radius dark:self.drawsDark];
    let greyscale = (self.value != 0);

    let coverColors = @[ NSColor.systemRedColor, NSColor.systemTealColor, NSColor.systemYellowColor ];

    // A row of covers under the title bar, measured off the window so they stay in it whatever size the
    // thumbnail is asked to be.
    let coverEdge = NSHeight(windowRect) * 0.36;
    let coverSpacing = coverEdge * 0.30;
    let rowWidth = (kMockCoverCount * coverEdge) + ((kMockCoverCount - 1) * coverSpacing);
    let firstLeft = NSMidX(windowRect) - (rowWidth / 2);
    let coverBottom = NSMinY(windowRect) + ((NSHeight(windowRect) - 6 - coverEdge) / 2);

    for (NSUInteger index = 0; index < kMockCoverCount; index++) {
        var coverColor = (NSColor *)coverColors[index];
        if (greyscale) {
            coverColor = [coverColor colorUsingColorSpace:NSColorSpace.genericGrayColorSpace] ?: coverColor;
        }

        let coverRect = NSMakeRect(firstLeft + (index * (coverEdge + coverSpacing)), coverBottom, coverEdge, coverEdge);
        [coverColor setFill];
        [[NSBezierPath bezierPathWithRoundedRect:coverRect xRadius:2.0 yRadius:2.0] fill];
    }
}

@end


#pragma mark - LWPlayerTintOption

/**
 Where the player takes its colour from, drawn as the bar it produces.

 The dynamic one is drawn in a colour of its own rather than in the accent, because the two thumbnails
 stand beside one another and a Mac set to blue would otherwise show the same picture twice.
 */
@interface LWPlayerTintOption : LWPreferencesOption
@end

@implementation LWPlayerTintOption

- (void)drawThumbnailInRect:(NSRect)rect radius:(CGFloat)radius {
    let dark = self.drawsDark;
    let backgroundColor = (dark ? [NSColor colorWithWhite:0.16 alpha:1.0] : [NSColor colorWithWhite:0.90 alpha:1.0]);
    [backgroundColor setFill];
    [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];

    let barRect = NSInsetRect(rect, kPlayerBarInset, NSHeight(rect) * kPlayerBarVerticalShare);
    let barRadius = NSHeight(barRect) / 2;
    [[self barColorForDark:dark] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:barRect xRadius:barRadius yRadius:barRadius] fill];

    // The cover at the left end, which is what the dynamic setting reads its colour from.
    let coverEdge = NSHeight(barRect) - (2 * kPlayerBarCoverInset);
    let coverRect = NSMakeRect(NSMinX(barRect) + kPlayerBarCoverInset,
                               NSMinY(barRect) + kPlayerBarCoverInset,
                               coverEdge, coverEdge);
    [[self coverTone] setFill];
    [[NSBezierPath bezierPathWithOvalInRect:coverRect] fill];

    // Two marks standing for everything the bar draws.
    [[self markColor] setFill];
    let markLeft = NSMaxX(coverRect) + kPlayerBarCoverInset;
    let markWidth = NSMaxX(barRect) - markLeft - kPlayerBarCoverInset;
    for (NSUInteger index = 0; index < 2; index++) {
        let markRect = NSMakeRect(markLeft,
                                  NSMidY(barRect) + (index == 0 ? 1.0 : -kPlayerBarMarkHeight - 2.0),
                                  markWidth * (index == 0 ? kPlayerBarTopMarkShare : kPlayerBarBottomMarkShare),
                                  kPlayerBarMarkHeight);
        [[NSBezierPath bezierPathWithRoundedRect:markRect xRadius:kPlayerBarMarkHeight / 2 yRadius:kPlayerBarMarkHeight / 2] fill];
    }
}

- (NSColor *)barColorForDark:(BOOL)dark {
    switch ((LWPlayerTintMode)self.value) {
        case LWPlayerTintModeNone:
            return (dark ? [NSColor colorWithWhite:0.32 alpha:1.0] : [NSColor colorWithWhite:0.55 alpha:1.0]);

        case LWPlayerTintModeDynamic:
            return kSampleCoverColor;

        case LWPlayerTintModeSystem:
            return NSColor.controlAccentColor;
    }
}

- (NSColor *)coverColor {
    return (self.value == LWPlayerTintModeSystem ? NSColor.controlAccentColor : kSampleCoverColor);
}

// The colour the cover stands for, taken down to where it reads as a picture lying on the bar rather
// than as part of it. The hue and the colour in it are kept, so it is still plainly the colour the bar
// took from it.
- (NSColor *)coverTone {
    let color = [self.coverColor colorUsingColorSpace:NSColorSpace.sRGBColorSpace] ?: self.coverColor;

    CGFloat hue = 0.0;
    CGFloat saturation = 0.0;
    CGFloat brightness = 0.0;
    CGFloat alpha = 0.0;
    [color getHue:&hue saturation:&saturation brightness:&brightness alpha:&alpha];

    return [NSColor colorWithHue:hue saturation:saturation brightness:brightness * kPlayerBarCoverBrightnessShare alpha:1.0];
}

// White in every picture of this picker, because what colour the marks take is what the picker below
// this one is about.
- (NSColor *)markColor {
    return NSColor.whiteColor;
}

@end


#pragma mark - LWPlayerDecorationOption

/**
 Whether what the player draws on itself takes the colour too, drawn as the bar it produces.

 The bar behind the marks carries the colour in both pictures, because this picker is about the marks
 and nothing else.
 */
@interface LWPlayerDecorationOption : LWPlayerTintOption
@end

@implementation LWPlayerDecorationOption

- (NSColor *)barColorForDark:(BOOL)dark {
    return kSampleCoverColor;
}

- (NSColor *)coverColor {
    return kSampleCoverColor;
}

- (NSColor *)markColor {
    if (self.value == 0) {
        return NSColor.whiteColor;
    }

    // The same colour the bar carries, taken to where it stands on it, which is what the player does
    // with it.
    return [NSColor colorWithHue:kSampleCoverHue saturation:kSampleCoverSaturation brightness:0.92 alpha:1.0];
}

@end


#pragma mark - LWPreferencesAppearance

@interface LWPreferencesAppearance ()
@property (nonatomic, strong) NSArray<LWPreferencesOption *> *appearanceOptions;
@property (nonatomic, strong) NSArray<LWPreferencesOption *> *desaturationOptions;
@property (nonatomic, strong) NSArray<LWPreferencesOption *> *playerTintOptions;
@property (nonatomic, strong) NSArray<LWPreferencesOption *> *playerDecorationOptions;
@property (nonatomic, strong) NSButton *spectrumCheckbox;
@end

@implementation LWPreferencesAppearance

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    self.preferencesId = LWPreferencesIdAppearance;

    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];

    [self setupUI];
}

- (void)setupUI {
    [self addAppearanceRow];
    [self addDesaturationRow];
    [self addPlayerTintRow];
    [self addPlayerDecorationRow];
    [self addSpectrumRow];

    [self updateUI];
}

// MARK: - Setup

- (void)addAppearanceRow {
    let options = @[
        [LWAppearanceOption optionWithValue:LWApplicationAppearanceLight],
        [LWAppearanceOption optionWithValue:LWApplicationAppearanceDark],
        [LWAppearanceOption optionWithValue:LWApplicationAppearanceAuto]
    ];
    let titles = @[
        NSLocalizedString(@"Light", @"Appearance choice"),
        NSLocalizedString(@"Dark", @"Appearance choice"),
        NSLocalizedString(@"Auto", @"Appearance choice, follows the system setting")
    ];

    @weakify(self);
    for (LWPreferencesOption *theOption in options) {
        theOption.selectionHandler = ^(NSInteger value) {
            @strongify(self);
            NSAppearance.applicationAppearance = (LWApplicationAppearance)value;
            [self updateUI];
        };
    }
    self.appearanceOptions = options;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Appearance", @"Appearance Selector Label")],
        [self pickerWithOptions:options titles:titles]
    ]];

    [self addDescription:NSLocalizedString(@"Auto follows what macOS is set to.", @"Prefs: Appearance Description")];
}

- (void)addDesaturationRow {
    let options = @[
        [LWDesaturationOption optionWithValue:0],
        [LWDesaturationOption optionWithValue:1]
    ];
    let titles = @[
        NSLocalizedString(@"In Color", @"Inactive window choice"),
        NSLocalizedString(@"Grayscale", @"Inactive window choice")
    ];

    @weakify(self);
    for (LWPreferencesOption *theOption in options) {
        theOption.selectionHandler = ^(NSInteger value) {
            @strongify(self);
            NSUserDefaults.standardUserDefaults.desaturatesWhenWindowIsInactive = (value != 0);
            [self updateUI];
        };
    }
    self.desaturationOptions = options;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Inactive Window", @"Inactive window Selector Label")],
        [self pickerWithOptions:options titles:titles]
    ]];

    [self addDescription:NSLocalizedString(@"While another window is in front, the covers can keep their color or give it up, which leaves whatever you are working in the only colorful thing on screen.", @"Prefs: Inactive Window Description")];
}

- (void)addPlayerTintRow {
    let options = @[
        [LWPlayerTintOption optionWithValue:LWPlayerTintModeNone],
        [LWPlayerTintOption optionWithValue:LWPlayerTintModeDynamic],
        [LWPlayerTintOption optionWithValue:LWPlayerTintModeSystem]
    ];
    let titles = @[
        NSLocalizedString(@"None", @"Player color choice"),
        NSLocalizedString(@"Dynamic", @"Player color choice, taken from the cover"),
        NSLocalizedString(@"System", @"Player color choice, the system accent color")
    ];

    @weakify(self);
    for (LWPreferencesOption *theOption in options) {
        theOption.selectionHandler = ^(NSInteger value) {
            @strongify(self);
            NSUserDefaults.standardUserDefaults.playerTintMode = (LWPlayerTintMode)value;
            [self updateUI];
        };
    }
    self.playerTintOptions = options;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Player Color", @"Player color Selector Label")],
        [self pickerWithOptions:options titles:titles]
    ]];

    [self addDescription:NSLocalizedString(@"Dynamic takes the color of the cover of whatever is playing, so the player changes with the podcast. System takes the accent color from System Settings.", @"Prefs: Player Color Description")];
}

- (void)addPlayerDecorationRow {
    let options = @[
        [LWPlayerDecorationOption optionWithValue:0],
        [LWPlayerDecorationOption optionWithValue:1]
    ];
    let titles = @[
        NSLocalizedString(@"Neutral", @"Player decorations choice"),
        NSLocalizedString(@"Tinted", @"Player decorations choice, in the color of the cover")
    ];

    @weakify(self);
    for (LWPreferencesOption *theOption in options) {
        theOption.selectionHandler = ^(NSInteger value) {
            @strongify(self);
            NSUserDefaults.standardUserDefaults.tintsPlayerDecorations = (value != 0);
            [self updateUI];
        };
    }
    self.playerDecorationOptions = options;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Player Controls", @"Player decorations Selector Label")],
        [self pickerWithOptions:options titles:titles]
    ]];

    [self addDescription:NSLocalizedString(@"The title, the figures, the symbols, the buttons and the analyzer are drawn in black or white, whichever reads on the player, or in the player's own color.", @"Prefs: Player Controls Description")];
}

// What the player draws beside the cover art whilst something is playing. It belongs with the other
// settings about how Playable looks rather than with the ones about sound: nothing about it is heard.
- (void)addSpectrumRow {
    let spectrumCheckbox = [NSButton checkboxWithTitle:NSLocalizedString(@"Show the spectrum in the player", @"Player Checkbox")
                                                target:self
                                                action:@selector(toggleSpectrum:)];
    spectrumCheckbox.translatesAutoresizingMaskIntoConstraints = NO;
    self.spectrumCheckbox = spectrumCheckbox;

    [self.settingsGrid addRowWithViews:@[
        [LWPreferencesBase settingsLabelWithString:NSLocalizedString(@"Analyzer", @"Player Checkbox Label")],
        spectrumCheckbox
    ]];

    [self addDescription:NSLocalizedString(@"The bars in the player, in the menu bar and in the panel it opens. Switched off, nothing is measured at all.", @"Prefs: Analyzer Description")];
}

// A sentence under the setting it explains, in the column the setting stands in. The empty cell keeps
// it out of the label column, which is where the name of the next setting goes.
- (void)addDescription:(NSString *)description {
    [self.settingsGrid addRowWithViews:@[
        NSGridCell.emptyContentView,
        [LWPreferencesBase settingsDescriptionWithString:description]
    ]];
}

// A row of choices, each with its name under it. Both pickers in this pane are built here, so they
// stand the same distance apart and carry their names in the same place.
- (NSStackView *)pickerWithOptions:(NSArray<LWPreferencesOption *> *)options titles:(NSArray<NSString *> *)titles {
    let columns = NSMutableArray.new;

    for (NSUInteger index = 0; index < options.count; index++) {
        let label = NSTextField.playableLabel;
        label.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
        label.alignment = NSTextAlignmentCenter;
        label.stringValue = titles[index];

        let column = [NSStackView stackViewWithViews:@[ options[index], label ]];
        column.orientation = NSUserInterfaceLayoutOrientationVertical;
        column.spacing = kLabelSpacing;
        [columns addObject:column];
    }

    let picker = [NSStackView stackViewWithViews:columns];
    picker.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    picker.alignment = NSLayoutAttributeTop;
    picker.spacing = kOptionSpacing;

    return picker;
}

// MARK: - Actions

// The system holds whether Playable is a login item, so the checkbox is put back to what the system says
// rather than to what was clicked. A refusal then shows as the box springing back, which is the truth.
- (void)toggleSpectrum:(NSButton *)sender {
    NSUserDefaults.standardUserDefaults.showsSpectrumAnalyzer = (sender.state == NSControlStateValueOn);
}

// MARK: - Helper

- (void)updateUI {
    let defaults = NSUserDefaults.standardUserDefaults;

    let chosenAppearance = NSAppearance.applicationAppearance;
    for (LWPreferencesOption *theOption in self.appearanceOptions) {
        theOption.selected = (theOption.value == chosenAppearance);
    }

    let desaturates = defaults.desaturatesWhenWindowIsInactive;
    for (LWPreferencesOption *theOption in self.desaturationOptions) {
        theOption.selected = ((theOption.value != 0) == desaturates);
    }

    let tintMode = defaults.playerTintMode;
    for (LWPreferencesOption *theOption in self.playerTintOptions) {
        theOption.selected = (theOption.value == tintMode);
    }

    self.spectrumCheckbox.state = (defaults.showsSpectrumAnalyzer ? NSControlStateValueOn : NSControlStateValueOff);

    let tintsDecorations = defaults.tintsPlayerDecorations;
    for (LWPreferencesOption *theOption in self.playerDecorationOptions) {
        theOption.selected = ((theOption.value != 0) == tintsDecorations);
    }
}

// MARK: - LWPreferencesWindowControllerProtocol

- (NSString *)preferenceIdentifier  { return self.preferencesIdentifier; }
- (NSString *)preferenceTitle       { return NSLocalizedString(@"Appearance", @"Preferences ViewController Title"); }

- (NSImage *)preferenceIcon {
    return [NSImage hierarchicalSymbolNamed:@"paintpalette"
                                  pointSize:kLWToolbarSymbolPointSize
                                description:NSLocalizedString(@"Appearance settings", @"Preferences toolbar symbol")];
}

@end
