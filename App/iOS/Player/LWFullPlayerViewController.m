#import "LWFullPlayerViewController.h"
#import "LWLivePlayer.h"
#import "LWPlayerPanel.h"
#import "LWAirPlayViewController.h"
#import "LWPodcastCover.h"
#import "LWPodcastPresentation.h"
#import "LWArtworkView.h"
#import "LWCatalogViewController.h"
#import "LWCatalogMessageView.h"
#import "PFUser+Podlive.h"

/// The 393 point reference has a 357 point deck and a 303 point cover.
static const CGFloat LWPanelMargin = 18;
/// Short screens scroll once shrinking the image further would crowd its badges.
static const CGFloat LWMinimumCover = 152;
/// Height and width of the round collapse control.
static const CGFloat LWCloseDiameter = 44;
/// Clear the safe area before the collapse button.
static const CGFloat LWCloseInset = 10;
/// Keep the corner badges below the collapse control.
static const CGFloat LWCoverGap = 26;
/// Separate title and listener count more closely than other rows.
static const CGFloat LWFieldGap = 4;
/// The title clears the cover and the panel clears the audience.
static const CGFloat LWMetadataGap = 18;
/// Move the panel edge as the analyzer appears or disappears without delaying playback actions.
static const NSTimeInterval LWPanelDuration = 0.25;
/// Duration in seconds of a complete dismissal. A released drag runs only the remaining share.
static const NSTimeInterval LWDismissDuration = 0.35;
/// A slow drag over this share of the screen closes the player.
static const CGFloat LWDismissShare = 0.3;
/// A flick at this speed in points per second closes it regardless of the distance.
static const CGFloat LWDismissSpeed = 700;

/// A backing layer keeps the gradient inside the screen bounds during rotation and crossfades.
@interface LWPlayerShine : UIView
/**
 Applies the same hue as the transport without another cover request or image sample.
 @param color Accepted dynamic color. A placeholder or another color mode clears the light.
 */
- (void)applyCoverColor:(nullable UIColor *)color;
@end

@implementation LWPlayerShine

/// UIKit sizes this layer with the background view, independently of the scrolling content.
+ (Class)layerClass { return CAGradientLayer.class; }

- (void)applyCoverColor:(UIColor *)color {
    /// The cover hides the center. Leave a faint tint even beyond the outer stop.
    CAGradientLayer *gradient = (CAGradientLayer *)self.layer;
    /// The dark surface needs more light to show the same hue as the light surface.
    CGFloat strength = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? 0.4 : 0.2;
    /// Increase Contrast keeps more of the system background behind the metadata.
    if (self.traitCollection.accessibilityContrast == UIAccessibilityContrastHigh) strength *= 0.5;
    /// The middle stop softens the transition below the cover. The rim extends behind the safe areas.
    const CGFloat middle = 0.46, rim = 0.14;
    NSArray *colors = color ? @[(id)[color colorWithAlphaComponent:strength].CGColor,
                                (id)[color colorWithAlphaComponent:strength * middle].CGColor,
                                (id)[color colorWithAlphaComponent:strength * rim].CGColor] : nil;
    if (gradient.colors == colors || [gradient.colors isEqual:colors]) return;
    LWCrossfade(self);
    gradient.colors = colors;
}
@end

/// Each presentation observes identity and counts; the panel owns transport updates.
@interface LWFullPlayerViewController () <UIGestureRecognizerDelegate, UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning>
/// The compact panel owns the active session and its only artwork binding.
@property (nonatomic, strong) LWPlayerPanel *compactPanel;
/// Each expansion creates a new controller. Only the completed presentation can dismiss once.
@property (nonatomic) BOOL readyToDismiss;
/// Dragging down anywhere outside the volume slider closes the player.
@property (nonatomic, strong) UIPanGestureRecognizer *drag;
/// Ties the dismissal to the finger. `nil` outside a drag, so the button keeps the system transition.
@property (nonatomic, strong) UIPercentDrivenInteractiveTransition *interaction;
/// Both surfaces receive the same transport publications.
@property (nonatomic, readonly) LWLivePlayer *player;
/// Pending choices remain available after dismissal through the catalog root.
@property (nonatomic, strong) LWPodcastFavorites *favorites;
/// This action follows the current channel across changes in playback identity.
@property (nonatomic, strong) UIButton *thumb;
/// An independent retry for pending favorite saves, even when the stream is interrupted.
@property (nonatomic, strong) UIButton *retry;
/// Last rendered choice, initially false. Count changes leave the thumb untouched.
@property (nonatomic) BOOL followed;
/// A stationary layer behind every control, initially transparent until real artwork arrives.
@property (nonatomic, strong) LWPlayerShine *shine;
/// The collapse control stays reachable even when large text requires scrolling.
@property (nonatomic, strong) UIButton *collapse;
/// One vertical surface for short screens and large text sizes.
@property (nonatomic, strong) UIScrollView *scroll;
/// Uses the catalog's image binding and state capsule.
@property (nonatomic, strong) LWPodcastCover *cover;
/// Scalable heading for the current channel.
@property (nonatomic, strong) UILabel *name;
/// Live audience in the same locale and format as details.
@property (nonatomic, strong) UILabel *listeners;
/// Controls and display stay bound while the channel changes.
@property (nonatomic, strong) LWPlayerPanel *panel;
/// Identity and generation gate asynchronous artwork updates independently of volume changes.
@property (nonatomic, copy) NSString *identifier;
/// A successful publication can update a cover URL without changing the channel.
@property (nonatomic) NSUInteger revision;
/// LiveQuery can change the badge between two artwork revisions.
@property (nonatomic) LWChannelState displayedState;
@end

@implementation LWFullPlayerViewController

- (LWLivePlayer *)player { return self.compactPanel.player; }

- (instancetype)initWithCompactPanel:(LWPlayerPanel *)compactPanel favorites:(LWPodcastFavorites *)favorites {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _compactPanel = compactPanel;
    _favorites = favorites;
    self.modalPresentationStyle = UIModalPresentationFullScreen;
    self.transitioningDelegate = self;
    if (UIAccessibilityIsReduceMotionEnabled()) self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    return self;
}

/// No title bar is required above the cover. The chevron only closes this presentation.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.shine = [[LWPlayerShine alloc] initWithFrame:self.view.bounds];
    self.shine.userInteractionEnabled = NO;
    self.shine.accessibilityElementsHidden = YES;
    [self.view addSubview:self.shine];
    self.collapse = [UIButton buttonWithType:UIButtonTypeSystem];
    self.collapse.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    self.collapse.tintColor = UIColor.labelColor;
    self.collapse.layer.cornerRadius = LWCloseDiameter / 2;
    [self.collapse setImage:[UIImage systemImageNamed:@"chevron.down"] forState:UIControlStateNormal];
    self.collapse.accessibilityLabel = NSLocalizedStringFromTable(@"Minimize Player", @"Playback", @"Collapse full player");
    [self.collapse addTarget:self action:@selector(minimize) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.collapse];
    self.scroll = UIScrollView.new;
    self.scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    self.scroll.backgroundColor = UIColor.clearColor;
    [self.view addSubview:self.scroll];
    self.drag = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(dragPlayer:)];
    self.drag.delegate = self;
    self.drag.maximumNumberOfTouches = 1;
    [self.view addGestureRecognizer:self.drag];
    /// Scrolling waits only until the drag declines its first movement.
    [self.scroll.panGestureRecognizer requireGestureRecognizerToFail:self.drag];
    self.cover = LWPodcastCover.new;
    [self.scroll addSubview:self.cover];
    self.name = UILabel.new;
    /// Rounded heading matches the title in the catalog details sheet.
    UIFontDescriptor *heading = [[UIFontDescriptor preferredFontDescriptorWithTextStyle:UIFontTextStyleTitle1] fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    self.name.font = [UIFont fontWithDescriptor:[heading fontDescriptorWithSymbolicTraits:UIFontDescriptorTraitBold] size:0];
    self.name.accessibilityTraits |= UIAccessibilityTraitHeader;
    self.listeners = UILabel.new;
    self.listeners.font = [UIFont preferredFontForTextStyle:UIFontTextStyleBody];
    self.listeners.textColor = UIColor.secondaryLabelColor;
    for (UILabel *label in @[self.name, self.listeners]) {
        label.textAlignment = NSTextAlignmentCenter;
        label.numberOfLines = 0;
        label.adjustsFontForContentSizeCategory = YES;
        [self.scroll addSubview:label];
    }
    if (self.favorites) {
        /// The thumb inherits the panel tint while the cover badge keeps its subscription color.
        UIButtonConfiguration *config = UIButtonConfiguration.plainButtonConfiguration;
        config.contentInsets = NSDirectionalEdgeInsetsZero;
        self.thumb = [UIButton buttonWithConfiguration:config primaryAction:nil];
        [self.thumb addTarget:self action:@selector(toggleFavorite) forControlEvents:UIControlEventTouchUpInside];
        self.retry = [LWCatalogMessageView retryButtonWithTarget:self action:@selector(retrySave)];
        self.retry.hidden = YES;
        [self.scroll addSubview:self.retry];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:LWPodcastFavoritesDidChangeNotification object:self.favorites];
    }
    self.panel = [[LWPlayerPanel alloc] initWithPlayer:self.player favoriteButton:self.thumb];
    /// Register before mirroring so an already decoded cover lights the first frame.
    __weak LWPlayerShine *shine = self.shine;
    self.panel.dynamicBackgroundChanged = ^(UIColor *color) { [shine applyCoverColor:color]; };
    __weak typeof(self) weakSelf = self;
    self.panel.showOutputs = ^{ [weakSelf showOutputs]; };
    [self.scroll addSubview:self.panel];
    [self.compactPanel mirrorArtworkIn:self.cover.artwork panel:self.panel];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:LWPlaybackDidChangeNotification object:self.player];
    [self refresh:nil];
}

/// The search for speakers begins with this sheet, not with the player.
- (void)showOutputs {
    if (self.presentedViewController) return;
    LWAirPlayViewController *page = [[LWAirPlayViewController alloc] initWithPlayer:self.player];
    [self presentViewController:page.airPlaySheet animated:LWMotionForView(self.view) != LWViewMotionNone completion:nil];
}

/// The current podcast can change while this presentation stays open.
- (void)toggleFavorite {
    LWChannel *channel = self.player.currentChannel;
    if (channel) [self.favorites toggleChannel:channel];
}

/// The pending choice can refer to a different podcast after switching streams.
- (void)retrySave { [self.favorites retry]; }

- (void)presentationDidFinish {
    self.readyToDismiss = YES;
    if (!self.player.currentChannel) [self minimize];
}

/// A presentation change has no effect on the stream or clock.
- (void)minimize {
    if (!self.readyToDismiss || !self.presentingViewController || self.isBeingDismissed) return;
    self.readyToDismiss = NO;
    self.modalTransitionStyle = UIAccessibilityIsReduceMotionEnabled() ? UIModalTransitionStyleCrossDissolve : UIModalTransitionStyleCoverVertical;
    /// With the output sheet open, dismissing from here would close only that sheet.
    UIViewController *host = self.presentedViewController ? self.presentingViewController : self;
    [host dismissViewControllerAnimated:LWMotionForView(self.view) != LWViewMotionNone completion:nil];
}

/// The volume slider keeps its own touches.
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
    for (UIView *view = touch.view; view; view = view.superview) {
        if ([view isKindOfClass:UISlider.class]) return NO;
    }
    return YES;
}

/// Only a downward movement from the top of the content closes the player.
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)recognizer {
    if (recognizer != self.drag) return YES;
    CGPoint velocity = [self.drag velocityInView:self.view];
    return self.readyToDismiss && self.scroll.contentOffset.y <= 0 && velocity.y > fabs(velocity.x);
}

/**
 Moves the player with the finger and decides on release whether it closes.
 @param drag Recognizer that already accepted a downward movement.
 */
- (void)dragPlayer:(UIPanGestureRecognizer *)drag {
    /// The container stays in place while the player's own view moves.
    UIView *space = self.view.window;
    CGFloat progress = MAX(0, MIN(1, [drag translationInView:space].y / MAX(1, CGRectGetHeight(self.view.bounds))));
    CGFloat speed = [drag velocityInView:space].y;
    switch (drag.state) {
        case UIGestureRecognizerStateBegan:
            if (LWMotionForView(self.view) != LWViewMotionNone) {
                self.interaction = UIPercentDrivenInteractiveTransition.new;
                self.interaction.completionCurve = UIViewAnimationCurveEaseOut;
            }
            [self minimize];
            break;
        case UIGestureRecognizerStateChanged:
            [self.interaction updateInteractiveTransition:progress];
            break;
        case UIGestureRecognizerStateEnded:
            if (speed > LWDismissSpeed || (progress > LWDismissShare && speed >= 0)) [self.interaction finishInteractiveTransition];
            else [self.interaction cancelInteractiveTransition];
            self.interaction = nil;
            break;
        case UIGestureRecognizerStateCancelled:
        case UIGestureRecognizerStateFailed:
            [self.interaction cancelInteractiveTransition];
            self.interaction = nil;
            break;
        default:
            break;
    }
}

- (id<UIViewControllerAnimatedTransitioning>)animationControllerForDismissedController:(UIViewController *)dismissed {
    return self.interaction ? self : nil;
}

- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForDismissal:(id<UIViewControllerAnimatedTransitioning>)animator {
    return self.interaction;
}

- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context { return LWDismissDuration; }

/// Slides the player off the screen, or fades it with Reduce Motion. The finger supplies the timing.
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    UIView *player = [context viewForKey:UITransitionContextFromViewKey];
    UIView *catalog = [context viewForKey:UITransitionContextToViewKey];
    if (catalog) {
        catalog.frame = [context finalFrameForViewController:[context viewControllerForKey:UITransitionContextToViewControllerKey]];
        [context.containerView insertSubview:catalog belowSubview:player];
    }
    BOOL slides = LWMotionForView(self.view) == LWViewMotionMove;
    [UIView animateWithDuration:LWDismissDuration delay:0 options:UIViewAnimationOptionCurveLinear animations:^{
        if (slides) player.transform = CGAffineTransformMakeTranslation(0, CGRectGetHeight(player.bounds));
        else player.alpha = 0;
    } completion:^(BOOL finished) {
        BOOL canceled = context.transitionWasCancelled;
        player.transform = CGAffineTransformIdentity;
        player.alpha = 1;
        if (!canceled) [player removeFromSuperview];
        [context completeTransition:!canceled];
        /// Playback can end during a drag that returns to the player.
        if (canceled) [self presentationDidFinish];
    }];
}

/// A failed stream still has a channel. Only a stop or a confirmed offline transition clears it.
- (void)refresh:(NSNotification *)note {
    LWChannel *channel = self.player.currentChannel;
    if (!channel) {
        [self.cover showMarksForChannel:nil favorite:NO];
        self.identifier = nil;
        [self minimize];
        return;
    }
    /// Membership and save failures can change independently of playback and of each other.
    BOOL followed = [self.favorites.channelIDs containsObject:channel.channelId];
    BOOL hideRetry = !self.favorites.saveError;
    if (self.retry && self.retry.hidden != hideRetry) {
        LWCrossfade(self.scroll);
        self.retry.hidden = hideRetry;
    }
    if (self.followed != followed || self.displayedState != channel.state || ![self.identifier isEqual:channel.channelId] ||
        self.revision != self.player.artworkRevision) {
        if (![self.name.text isEqual:channel.podcastTitle]) LWCrossfade(self.scroll);
        if (self.thumb && (!self.identifier || self.followed != followed)) {
            LWCrossfade(self.thumb);
            [LWPodcastCover configureThumb:self.thumb favorite:followed];
        }
        self.followed = followed;
        self.displayedState = channel.state;
        self.identifier = channel.channelId;
        self.revision = self.player.artworkRevision;
        [self.cover showMarksForChannel:channel favorite:followed];
        self.cover.isAccessibilityElement = self.cover.marks.length > 0;
        self.cover.accessibilityLabel = self.cover.marks;
        self.name.text = channel.podcastTitle;
    }
    if (![self.listeners.text isEqual:channel.audienceText]) {
        LWCrossfade(self.listeners);
        self.listeners.text = channel.audienceText;
    }
    [self.view setNeedsLayout];
}

/// Size the cover from the remaining room, reserving space for the full meter even when hidden.
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect safe = self.view.safeAreaLayoutGuide.layoutFrame;
    CGFloat width = safe.size.width;
    self.collapse.frame = CGRectMake(safe.origin.x + LWPanelMargin, safe.origin.y + LWCloseInset, LWCloseDiameter, LWCloseDiameter);
    CGFloat top = CGRectGetMaxY(self.collapse.frame);
    CGFloat viewport = MAX(0, CGRectGetMaxY(safe) - top);
    self.scroll.frame = CGRectMake(safe.origin.x, top, width, viewport);
    CGFloat content = MAX(1, width - 2 * LWPanelMargin);
    CGFloat title = ceil([self.name sizeThatFits:CGSizeMake(content, CGFLOAT_MAX)].height);
    CGFloat audience = ceil([self.listeners sizeThatFits:CGSizeMake(content, CGFLOAT_MAX)].height);
    /// Reserve a wrapping save failure between the audience and the deck only while retry is possible.
    CGFloat retryHeight = self.retry && !self.retry.hidden ? ceil([self.retry sizeThatFits:CGSizeMake(content, CGFLOAT_MAX)].height) : 0;
    CGFloat fixed = LWCoverGap + 2 * LWMetadataGap + title + LWFieldGap + audience + retryHeight + LWPlayerPanel.expandedHeight + LWPanelMargin;
    CGFloat edge = MIN(content, MIN(LWPlayerPanel.coverEdge, MAX(LWMinimumCover, viewport - fixed)));
    self.cover.frame = CGRectMake((width - edge) / 2, LWCoverGap, edge, edge);
    /// Anchor the light to the resting cover position so it stays still during scrolling.
    self.shine.frame = self.view.bounds;
    if (!CGRectIsEmpty(self.shine.bounds)) {
        /// Extend the ellipse to both sides of the screen and below the controls.
        CAGradientLayer *gradient = (CAGradientLayer *)self.shine.layer;
        CGFloat centerY = (top + CGRectGetMidY(self.cover.frame)) / CGRectGetHeight(self.shine.bounds);
        const CGFloat horizontalRadius = 0.9, verticalRadius = 0.8;
        gradient.type = kCAGradientLayerRadial;
        gradient.startPoint = CGPointMake(0.5, centerY);
        gradient.endPoint = CGPointMake(gradient.startPoint.x + horizontalRadius, centerY + verticalRadius);
    }
    self.name.frame = CGRectMake(LWPanelMargin, CGRectGetMaxY(self.cover.frame) + LWMetadataGap, content, title);
    self.listeners.frame = CGRectMake(LWPanelMargin, CGRectGetMaxY(self.name.frame) + LWFieldGap, content, audience);
    self.retry.frame = CGRectMake(LWPanelMargin, CGRectGetMaxY(self.listeners.frame), content, retryHeight);
    CGFloat controls = self.panel.intrinsicContentSize.height;
    CGFloat bottom = MAX(viewport - LWPanelMargin, CGRectGetMaxY(self.listeners.frame) + retryHeight + LWMetadataGap + controls);
    /// Only changes to the meter's height animate here. UIKit drives the outer rotation.
    CGRect frame = CGRectMake(LWPanelMargin, bottom - controls, content, controls);
    /// Dissolve the whole footprint in place when a spatial resize is inappropriate.
    LWViewMotion motion = self.panel.bounds.size.height > 0 && self.panel.bounds.size.height != controls ? LWMotionForView(self.panel) : LWViewMotionNone;
    if (motion == LWViewMotionFade) LWCrossfade(self.scroll);
    if (motion == LWViewMotionMove) {
        [UIView animateWithDuration:LWPanelDuration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ self.panel.frame = frame; [self.panel layoutIfNeeded]; } completion:nil];
    } else {
        self.panel.frame = frame;
    }
    self.scroll.contentSize = CGSizeMake(width, bottom + LWPanelMargin);
}
@end
