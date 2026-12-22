#import "LWFullPlayerViewController.h"
#import "LWLivePlayer.h"
#import "LWPlayerPanel.h"
#import "LWPodcastCover.h"
#import "LWPodcastPresentation.h"
#import "LWArtworkView.h"
#import "LWCatalogViewController.h"

/// The 393 point reference has a 357 point deck and a 303 point cover.
static const CGFloat LWPanelMargin = 18;
/// The square cover stays centered as available height changes.
static const CGFloat LWReferenceCover = 303;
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

/// Each presentation observes identity and counts; the panel owns transport updates.
@interface LWFullPlayerViewController ()
/// Shared session retained for the entire presentation.
@property (nonatomic, strong) LWLivePlayer *player;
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
@end

@implementation LWFullPlayerViewController

- (instancetype)initWithPlayer:(LWLivePlayer *)player {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;
    _player = player;
    self.modalPresentationStyle = UIModalPresentationFullScreen;
    if (UIAccessibilityIsReduceMotionEnabled()) self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    return self;
}

/// No title bar is required above the cover. The chevron only closes this presentation.
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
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
    self.scroll.backgroundColor = self.view.backgroundColor;
    [self.view addSubview:self.scroll];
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
    self.panel = [[LWPlayerPanel alloc] initWithPlayer:self.player];
    [self.scroll addSubview:self.panel];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refresh:) name:LWPlaybackDidChangeNotification object:self.player];
    [self refresh:nil];
}

/// Dismiss on stop even if it arrived during the presentation animation.
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!self.player.currentChannel) [self minimize];
}

/// A presentation change has no effect on the stream or clock.
- (void)minimize {
    if (!self.presentingViewController || self.isBeingDismissed || self.isBeingPresented) return;
    self.modalTransitionStyle = UIAccessibilityIsReduceMotionEnabled() ? UIModalTransitionStyleCrossDissolve : UIModalTransitionStyleCoverVertical;
    [self dismissViewControllerAnimated:LWMotionForView(self.view) != LWViewMotionNone completion:nil];
}

/// A failed stream still has a channel. Only a stop or a confirmed offline transition clears it.
- (void)refresh:(NSNotification *)note {
    LWChannel *channel = self.player.currentChannel;
    if (!channel) {
        [self.cover showChannel:nil favorite:NO];
        self.identifier = nil;
        [self minimize];
        return;
    }
    if (![self.identifier isEqual:channel.channelId] || self.revision != self.player.artworkRevision) {
        LWCrossfade(self.scroll);
        self.identifier = channel.channelId;
        self.revision = self.player.artworkRevision;
        self.cover.artwork.revision = self.revision;
        self.cover.artwork.pixelLimit = [LWArtworkView pixelsForEdge:LWReferenceCover scale:self.traitCollection.displayScale];
        [self.cover showChannel:channel favorite:NO];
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
    CGFloat fixed = LWCoverGap + 2 * LWMetadataGap + title + LWFieldGap + audience + LWPlayerPanel.expandedHeight + LWPanelMargin;
    CGFloat edge = MIN(content, MIN(LWReferenceCover, MAX(LWMinimumCover, viewport - fixed)));
    self.cover.frame = CGRectMake((width - edge) / 2, LWCoverGap, edge, edge);
    self.name.frame = CGRectMake(LWPanelMargin, CGRectGetMaxY(self.cover.frame) + LWMetadataGap, content, title);
    self.listeners.frame = CGRectMake(LWPanelMargin, CGRectGetMaxY(self.name.frame) + LWFieldGap, content, audience);
    CGFloat controls = self.panel.intrinsicContentSize.height;
    CGFloat bottom = MAX(viewport - LWPanelMargin, CGRectGetMaxY(self.listeners.frame) + LWMetadataGap + controls);
    /// Only changes to the meter's height animate here. UIKit drives the outer rotation.
    CGRect frame = CGRectMake(LWPanelMargin, bottom - controls, content, controls);
    if (self.panel.bounds.size.height > 0 && self.panel.bounds.size.height != controls && LWMotionForView(self.panel) == LWViewMotionMove) {
        [UIView animateWithDuration:LWPanelDuration delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                         animations:^{ self.panel.frame = frame; [self.panel layoutIfNeeded]; } completion:nil];
    } else {
        self.panel.frame = frame;
    }
    self.scroll.contentSize = CGSizeMake(width, bottom + LWPanelMargin);
}
@end
