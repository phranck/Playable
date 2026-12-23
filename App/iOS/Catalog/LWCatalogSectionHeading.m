#import "LWCatalogSectionHeading.h"
#import "LWAppLanguage.h"

/// Aligns the text with the covers below.
static const CGFloat LWHeadingInset = 12;
/// The smallest height a finger reaches reliably.
static const CGFloat LWHeadingHeight = 44;
/// A pressed heading dims like a system button.
static const CGFloat LWPressedAlpha = 0.4;
/// Matches the fade of the captions while covers change places.
static const NSTimeInterval LWArrivalDuration = 0.25;
static NSString *const LWArrivalKey = @"LWHeadingArrival";

@interface LWCatalogSectionHeading ()
/// Title, count and period share one text, so they wrap together.
@property (nonatomic, strong) UILabel *label;
/// Points at the title while collapsed and down while expanded.
@property (nonatomic, strong) UIImageView *arrow;
/// Covers the whole heading and stays invisible.
@property (nonatomic, strong) UIButton *control;
@property (nonatomic, copy) NSString *title;
/// Second line, absent for a section without a period.
@property (nonatomic, copy) NSString *period;
@property (nonatomic) NSUInteger count;
@end

@implementation LWCatalogSectionHeading

/// One text style above the names in the list.
+ (UIFont *)fontForTraits:(UITraitCollection *)traits {
    UIFontDescriptor *heading = [UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleTitle3 compatibleWithTraitCollection:traits];
    return [UIFont fontWithDescriptor:[heading fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0];
}

/// The arrow grows with the text and keeps its own column.
+ (CGFloat)arrowEdgeForTraits:(UITraitCollection *)traits {
    return ceil([self fontForTraits:traits].lineHeight);
}

+ (NSString *)textForCount:(NSUInteger)count {
    return [[NSString alloc] initWithFormat:@"%lu" locale:LWAppLanguage.locale, (unsigned long)count];
}

+ (NSAttributedString *)textForTitle:(NSString *)title period:(NSString *)period count:(NSUInteger)count traits:(UITraitCollection *)traits {
    UIFont *font = [self fontForTraits:traits];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:title attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.labelColor}];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  " stringByAppendingString:[self textForCount:count]]
        attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: UIColor.secondaryLabelColor}]];
    if (period) [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"\n" stringByAppendingString:period] attributes:@{
        NSFontAttributeName: [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline compatibleWithTraitCollection:traits],
        NSForegroundColorAttributeName: UIColor.secondaryLabelColor
    }]];
    return text;
}

+ (CGFloat)textWidthForWidth:(CGFloat)width collapsible:(BOOL)collapsible traits:(UITraitCollection *)traits {
    return MAX(1, width - 2 * LWHeadingInset - (collapsible ? [self arrowEdgeForTraits:traits] + LWHeadingInset : 0));
}

+ (CGFloat)heightForTitle:(NSString *)title period:(NSString *)period count:(NSUInteger)count
              collapsible:(BOOL)collapsible width:(CGFloat)width traits:(UITraitCollection *)traits {
    CGSize space = CGSizeMake([self textWidthForWidth:width collapsible:collapsible traits:traits], CGFLOAT_MAX);
    CGRect text = [[self textForTitle:title period:period count:count traits:traits] boundingRectWithSize:space options:NSStringDrawingUsesLineFragmentOrigin context:nil];
    return MAX(LWHeadingHeight, ceil(CGRectGetHeight(text)) + 2 * LWHeadingInset);
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _label = UILabel.new;
    _label.numberOfLines = 0;
    _label.accessibilityTraits |= UIAccessibilityTraitHeader;
    _arrow = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"]];
    _arrow.contentMode = UIViewContentModeCenter;
    _arrow.tintColor = UIColor.secondaryLabelColor;
    _control = [UIButton buttonWithType:UIButtonTypeCustom];
    _control.accessibilityTraits = UIAccessibilityTraitButton | UIAccessibilityTraitHeader;
    [_control addTarget:self action:@selector(tapped) forControlEvents:UIControlEventTouchUpInside];
    /// The button is a subview and must not retain this view.
    __weak typeof(self) weakSelf = self;
    _control.configurationUpdateHandler = ^(UIButton *button) {
        CGFloat alpha = button.highlighted ? LWPressedAlpha : 1;
        weakSelf.label.alpha = alpha;
        weakSelf.arrow.alpha = alpha;
    };
    for (UIView *view in @[_label, _arrow, _control]) [self addSubview:view];
    [self registerForTraitChanges:@[UITraitPreferredContentSizeCategory.class, UITraitLegibilityWeight.class] withAction:@selector(updateText)];
    return self;
}

- (UIButton *)button {
    return self.control.hidden ? nil : self.control;
}

- (void)tapped {
    if (self.toggle) self.toggle();
}

- (void)showTitle:(NSString *)title period:(NSString *)period count:(NSUInteger)count {
    self.control.hidden = YES;
    [self bindTitle:title period:period count:count];
}

- (void)showTitle:(NSString *)title period:(NSString *)period count:(NSUInteger)count expanded:(BOOL)expanded {
    self.control.hidden = NO;
    self.arrow.transform = expanded ? CGAffineTransformMakeRotation(M_PI_2) : CGAffineTransformIdentity;
    self.control.accessibilityExpandedStatus = expanded ? UIAccessibilityExpandedStatusExpanded : UIAccessibilityExpandedStatusCollapsed;
    [self bindTitle:title period:period count:count];
}

- (void)bindTitle:(NSString *)title period:(NSString *)period count:(NSUInteger)count {
    self.title = title;
    self.period = period;
    self.count = count;
    self.arrow.hidden = self.control.hidden;
    self.label.isAccessibilityElement = self.control.hidden;
    for (UIView *element in @[self.label, self.control]) {
        element.accessibilityLabel = period ? [NSString stringWithFormat:@"%@, %@", title, period] : title;
        element.accessibilityValue = [LWCatalogSectionHeading textForCount:count];
    }
    [self updateText];
}

- (void)updateText {
    if (!self.title) return;
    self.label.attributedText = [LWCatalogSectionHeading textForTitle:self.title period:self.period count:self.count traits:self.traitCollection];
    self.arrow.preferredSymbolConfiguration = [UIImageSymbolConfiguration configurationWithFont:[LWCatalogSectionHeading fontForTraits:self.traitCollection]
                                                                                         scale:UIImageSymbolScaleSmall];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect bounds = self.bounds;
    self.control.frame = bounds;
    CGFloat width = [LWCatalogSectionHeading textWidthForWidth:CGRectGetWidth(bounds) collapsible:!self.control.hidden traits:self.traitCollection];
    self.label.frame = CGRectMake(LWHeadingInset, 0, width, CGRectGetHeight(bounds));
    /// A rotated view has no usable frame, so bounds and center place the arrow.
    CGFloat edge = [LWCatalogSectionHeading arrowEdgeForTraits:self.traitCollection];
    self.arrow.bounds = CGRectMake(0, 0, edge, edge);
    self.arrow.center = CGPointMake(CGRectGetWidth(bounds) - LWHeadingInset - edge / 2, CGRectGetMidY(bounds));
}

- (void)animateArrival {
    CABasicAnimation *arrival = [CABasicAnimation animationWithKeyPath:@"opacity"];
    arrival.fromValue = @0;
    arrival.toValue = @1;
    arrival.duration = LWArrivalDuration;
    [self.layer addAnimation:arrival forKey:LWArrivalKey];
}

- (void)finishLayoutTransition {
    [self.layer removeAnimationForKey:LWArrivalKey];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self finishLayoutTransition];
    self.toggle = nil;
}

@end
