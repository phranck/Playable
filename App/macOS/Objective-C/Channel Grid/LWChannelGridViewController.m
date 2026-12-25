//
//  Created by Frank Gregor on 28/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWChannelGridViewController.h"
#import "LWChannelGridContent.h"
#import "LWChannelGridSectionHeaderView.h"
#import "LWChannelGridItemDetailView.h"
#import "LWChannel+PodcastText.h"
#import "LWChannelGridItem.h"
#import "LWChannelGridItemView.h"
#import "LWChannelGridFlowLayout.h"
#import "LWChannel.h"
#import "LWContentUnavailableView.h"

#import "LWChannel+Convenience.h"
#import "NSDictionary+Playable.h"
#import "NSImage+Playable.h"
#import "NSImageView+Playable.h"
#import "NSView+Playable.h"
#import "NSWindow+Playable.h"

#import "PFUser+Playable.h"

static NSString *const kItemIdentifier               = @"item";
static NSString *const kDetailedItemIdentifier       = @"detailedItem";
static NSString *const kHeaderIdentifier             = @"sectionHeader";
static NSString *const kItemDetailViewIdentifier     = @"itemDetailViewIdentifier";

// What stands over the grid whilst nothing is subscribed. The same mark the podcasts themselves carry
// when they are, with a line through it.
static NSString *const kNothingSubscribedSymbolName = @"hand.thumbsup.slash";


@interface LWChannelGridViewController () <NSCollectionViewDelegateFlowLayout, NSCollectionViewDataSource, LWChannelGridItemDelegate, LWChannelGridItemDetailViewDelegate>
@property (nonatomic, strong) NSView *gridClipView;
@property (nonatomic, strong) NSScrollView *scrollView;
@property (nonatomic, strong) NSCollectionView *collectionView;

/// What the grid shows at this moment, or nil until the first catalog has arrived.
@property (nullable, nonatomic, strong) LWChannelGridContent *content;

/// The values of `LWActivitySection` the listener has collapsed.
@property (nonatomic, copy) NSIndexSet *collapsedSections;

/// What stands over the grid whilst the subscribed podcasts are empty, and nothing otherwise.
@property (nullable, nonatomic, strong) LWContentUnavailableView *nothingSubscribedView;

/// Whether a change is being shown, which takes about a second and must not be interrupted by another.
@property (nonatomic, assign, getter=isShowingAChange) BOOL showingAChange;

/// Whether something changed whilst that was happening, which is looked at again once it has finished.
@property (nonatomic, assign) BOOL changeWaiting;

/// Whether that something was a search or a new session, which rebuilds the grid instead of moving it.
@property (nonatomic, assign) BOOL reloadWaiting;
@end

@implementation LWChannelGridViewController

- (void)loadView {
    self.view = NSView.new;
    self.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addVibrancyBlendingMode:NSVisualEffectBlendingModeBehindWindow];
}

- (void)viewDidLoad {
    [self setupUI];
    [self setupConstraints];
    [self setupNotifications];

    [LWChannelManager.sharedManager refreshWithCompletion:nil];
    [super viewDidLoad];
}

/**
 Installs the first usable snapshot, including an empty one. Catch-up emits no individual changes
 before this point. Later changes use the grid's normal batch updates.
 @param note A completed load from the shared manager on the main queue.
 */
- (void)showFirstCatalog:(NSNotification *)note {
    LWChannelManager *manager = note.object;
    if (!manager.liveChannels) return;
    [NSNotificationCenter.defaultCenter removeObserver:self name:note.name object:manager];
    self.collectionView.alphaValue = 0;
    [self reloadContent];

    @weakify(self);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            @strongify(self);
            context.duration = 0.75;
            self.collectionView.animator.alphaValue = 1.0;
        } completionHandler:nil];
    });
}

// The window's corners are rounded, and the grid stops short of the bottom edge whilst reaching the
// sides, so it is the two bottom corners of the grid that meet a curve. Rounding them by the same
// figure the items take keeps a row being scrolled past from poking into the window's corner.
- (void)viewDidLayout {
    [super viewDidLayout];

    // On a plain view of this controller's own rather than on the scroll view, because a scroll view
    // manages the layers of its clip view for responsive scrolling and does not leave a rounding on
    // them.
    self.gridClipView.layer.cornerRadius = LWGridClipCornerRadius(self.view.window);
    self.gridClipView.layer.maskedCorners = (kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner);
    self.gridClipView.layer.masksToBounds = YES;

}

// The scroller is inset along with the content, otherwise its knob ends up under the player where
// nobody can reach it.
- (void)setTopInset:(CGFloat)topInset bottomInset:(CGFloat)bottomInset {
    let contentInsets = NSEdgeInsetsMake(topInset, 0, bottomInset, 0);
    if (NSEdgeInsetsEqual(contentInsets, self.scrollView.contentInsets)) {
        return;
    }

    self.scrollView.contentInsets = contentInsets;
    self.scrollView.scrollerInsets = contentInsets;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

// MARK: - Setup

- (void)setupNotifications {
    let nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(showFirstCatalog:) name:LWCatalogDidFinishLoadingNotification object:LWChannelManager.sharedManager];
    [nc addObserver:self selector:@selector(handleCatalogDidRegroupNotification:)              name:LWCatalogDidRegroupNotification object:LWChannelManager.sharedManager];
    [nc addObserver:self selector:@selector(handlePushNotificationChannelStateUpdated:)         name:LWPushNotificationChannelStateUpdated object:nil];
    [nc addObserver:self selector:@selector(handleChannelFollowerCountUpdatedNotification:)   name:LWChannelFollowerCountUpdatedNotification object:nil];
    [nc addObserver:self selector:@selector(handleDidChangeChannelFilterCriteriaNotification:)  name:LWDidChangeChannelFilterCriteriaNotification object:nil];
    [nc addObserver:self selector:@selector(handleDidChangeChannelSearchTermNotification:)      name:LWDidChangeChannelSearchTermNotification object:nil];
    [nc addObserver:self selector:@selector(handleUserSessionRecoveredNotification:)           name:LWUserSessionRecoveredNotification object:nil];
}

- (void)setupUI {
    self.view.wantsLayer = YES;

    NSScrollView *scrollView = NSScrollView.new;
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    scrollView.wantsLayer = YES;
    scrollView.borderType = NSNoBorder;
    scrollView.scrollerStyle = NSScrollerStyleOverlay;
    scrollView.hasVerticalScroller = YES;
    scrollView.hasHorizontalScroller = NO;
    scrollView.automaticallyAdjustsContentInsets = NO;

    // The grid pulls away from its ends and springs back, including when there are too few podcasts to
    // fill the window. Left on its own, AppKit only allows that once the content is taller than the
    // view, so a short list would stop dead at both ends whilst a long one gave way.
    scrollView.verticalScrollElasticity = NSScrollElasticityAllowed;
    self.scrollView = scrollView;


    let gridClipView = NSView.new;
    gridClipView.translatesAutoresizingMaskIntoConstraints = NO;
    gridClipView.wantsLayer = YES;

    // The view's own property rather than the layer's masksToBounds. AppKit writes this onto the layer
    // on every display pass, so a layer told to mask directly is told not to again a moment later.
    gridClipView.clipsToBounds = YES;
    self.gridClipView = gridClipView;


    NSCollectionView *collectionView = NSCollectionView.new;
    collectionView.wantsLayer = YES;
    collectionView.collectionViewLayout = LWChannelGridFlowLayout.new;
    collectionView.selectable = YES;
    collectionView.allowsMultipleSelection = NO;
    collectionView.allowsEmptySelection = YES;
    collectionView.delegate = self;
    collectionView.dataSource = self;
    collectionView.layer.backgroundColor = NSColor.clearColor.CGColor;
    collectionView.backgroundColors = @[ NSColor.clearColor ];

    [collectionView registerClass:LWChannelGridItem.class              forItemWithIdentifier:kItemIdentifier];
    [collectionView registerClass:LWChannelGridSectionHeaderView.class forSupplementaryViewOfKind:NSCollectionElementKindSectionHeader withIdentifier:kHeaderIdentifier];
    [collectionView registerClass:LWChannelGridItemDetailView.class    forSupplementaryViewOfKind:LWCollectionElementKindItemDetail   withIdentifier:kItemDetailViewIdentifier];

    self.collectionView = collectionView;


    self.scrollView.documentView = self.collectionView;
    [self.view addSubview:self.gridClipView];
    [self.gridClipView addSubview:self.scrollView];
}

// The scroll view fills the window edge to edge and never moves. What the title bar and the player
// need is kept as content insets instead, in -updateContentInsets.
- (void)setupConstraints {
    [NSLayoutConstraint activateConstraints:@[
        [self.gridClipView.topAnchor constraintEqualToAnchor:self.gridClipView.superview.topAnchor],
        // The same distance from the window on three sides, which is what lets the rounding below be
        // concentric with the window's own corner. Only the top is left flush, because the grid passes
        // behind the title bar there on purpose.
        //
        // It sits on the scroll view rather than on this controller's view, because that view carries
        // the vibrant backdrop and shortening it would leave the window's own colour showing as a
        // stripe. A section inset would not do it either: that belongs to the content, so it shows at
        // the end of the list and nowhere else, whilst a row being scrolled past runs into the edge.
        [self.gridClipView.bottomAnchor constraintEqualToAnchor:self.gridClipView.superview.bottomAnchor
                                                       constant:-kLWGridEdgePadding],
        [self.gridClipView.leftAnchor constraintEqualToAnchor:self.gridClipView.superview.leftAnchor
                                                     constant:kLWGridClipInset],
        [self.gridClipView.rightAnchor constraintEqualToAnchor:self.gridClipView.superview.rightAnchor
                                                      constant:-kLWGridClipInset],

        [self.scrollView.topAnchor constraintEqualToAnchor:self.gridClipView.topAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.gridClipView.bottomAnchor],
        [self.scrollView.leftAnchor constraintEqualToAnchor:self.gridClipView.leftAnchor],
        [self.scrollView.rightAnchor constraintEqualToAnchor:self.gridClipView.rightAnchor],
    ]];
}

// MARK: - Custom Accessors

// A grid without a store starts the way one with an empty store does.
- (NSIndexSet *)collapsedSections {
    if (!_collapsedSections) {
        _collapsedSections = [LWActivitySections collapsedSectionsInDefaults:nil];
    }

    return _collapsedSections;
}

- (void)setDefaults:(NSUserDefaults *)defaults {
    _defaults = defaults;

    self.collapsedSections = [LWActivitySections collapsedSectionsInDefaults:defaults];
    _sortOrder = [LWActivitySections orderInDefaults:defaults];
}

- (void)setSortOrder:(LWActivityOrder)sortOrder {
    if (_sortOrder == sortOrder) {
        return;
    }

    _sortOrder = sortOrder;
    [LWActivitySections storeOrder:sortOrder inDefaults:self.defaults];

    @weakify(self);
    [self closeOpenDetailViewThen:^{
        @strongify(self);
        [self showCurrentContent];
    }];
}

// Every route that puts a list in place assigns this, from the first fetch to each step of a change, so
// this is the one place that has to ask whether there is anything to show.
- (void)setContent:(LWChannelGridContent *)content {
    _content = content;

    [self updateNothingSubscribedView];
}

/**
 Shows or hides what stands in for an empty grid.

 Only for the subscribed podcasts. An empty list of everything available means the fetch has not
 answered yet or the network is away, which is a different thing to say and is not said here.
 */
- (void)updateNothingSubscribedView {
    let subscribed = (LWChannelManager.sharedManager.channelFilterCriteria == LWChannelFilterCriteriaSubscribed);
    var empty = YES;
    for (NSArray<LWChannel *> *channels in self.content.channels.allValues) {
        empty = empty && channels.count == 0;
    }

    if (!subscribed || !empty) {
        [self.nothingSubscribedView removeFromSuperview];
        self.nothingSubscribedView = nil;

        return;
    }

    if (self.nothingSubscribedView) {
        return;
    }

    let nothingSubscribed = [LWContentUnavailableView viewWithSymbolNamed:kNothingSubscribedSymbolName
                                                                     title:NSLocalizedString(@"No favorites yet", @"Empty grid")
                                                                   message:NSLocalizedString(@"Podcasts you mark with the thumb appear here, live or not.", @"Empty grid explanation")];
    self.nothingSubscribedView = nothingSubscribed;
    [self.gridClipView addSubview:nothingSubscribed];

    [NSLayoutConstraint activateConstraints:@[
        [nothingSubscribed.centerXAnchor constraintEqualToAnchor:self.gridClipView.centerXAnchor],
        [nothingSubscribed.centerYAnchor constraintEqualToAnchor:self.gridClipView.centerYAnchor],
    ]];
}

// MARK: - Helper

/**
 Reads the catalog the way the toolbar segment and the search field currently leave it.

 Everything available is divided by the latest activity. The favorites keep live and offline.
 */
- (LWChannelGridContent *)currentContent {
    let manager = LWChannelManager.sharedManager;
    let catalog = manager.channelsForCurrentFilterCriteria;

    if (manager.channelFilterCriteria == LWChannelFilterCriteriaSubscribed) {
        return [LWChannelGridContent contentWithCatalog:catalog];
    }

    return [LWChannelGridContent contentByActivityWithCatalog:catalog
                                                          now:NSDate.date
                                                    searching:(manager.searchTerm != nil)
                                            collapsedSections:self.collapsedSections
                                                        order:self.sortOrder];
}

/// Rebuilds the grid outright, for a list that differs from the last one in ways no movement explains.
- (void)reloadContent {
    // A movement in hand counts the items it was started with, so the grid under it stays as it is.
    if (self.isShowingAChange) {
        self.reloadWaiting = YES;
        return;
    }

    self.content = self.currentContent;
    [self.collectionView reloadData];
    [self updateHeaderViews];
    [(LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout resetLiveSection];
}

/**
 Shows whatever has changed since the grid was last put in place.

 One change at a time. Showing one takes about a second, and a second one starting in the middle animates
 against a list that is already moving, which AppKit ends the app over. What arrives meanwhile is only
 noted here and worked out afresh in -finishShowingAChange.
 */
- (void)showCurrentContent {
    // The first catalog is put in place by -showFirstCatalog:, and there is nothing to compare before.
    if (!self.content) {
        return;
    }

    if (self.isShowingAChange) {
        self.changeWaiting = YES;
        return;
    }

    // Compared and handed on in one piece. Read a second time, a podcast could have grown old enough for the
    // next section in between, and the grid would be told the wrong places.
    let updated = self.currentContent;
    [self.content compareWithContent:updated completion:^(NSSet<NSIndexPath *> *itemsToDelete, NSSet<NSIndexPath *> *itemsToInsert, NSDictionary<NSIndexPath *, NSIndexPath *> *itemsToMove) {
        let layout = (LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout;

        if (itemsToDelete.count == 0 && itemsToInsert.count == 0 && itemsToMove.count == 0) {
            // A heading can still come, go or count differently, where the podcasts behind it are collapsed.
            self.content = updated;
            [layout invalidateLayout];
            [self updateHeaderViews];
            [self refreshShownPodcasts];
            return;
        }

        // The panel belongs to a podcast that is about to leave its place.
        let openIndexPath = layout.selectedIndexPath;
        if (openIndexPath && ([itemsToDelete containsObject:openIndexPath] || itemsToMove[openIndexPath])) {
            @weakify(self);
            [self closeOpenDetailViewThen:^{
                @strongify(self);
                [self showCurrentContent];
            }];
            return;
        }

        [self showContent:updated itemsToDelete:itemsToDelete itemsToInsert:itemsToInsert itemsToMove:itemsToMove];
    }];
}

/// Whether all of these places lie in sections that are being collapsed or expanded.
- (BOOL)areOnlyTogglingAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths inContent:(LWChannelGridContent *)updated {
    for (NSIndexPath *indexPath in indexPaths) {
        if ([self.content hidesPodcastsInSection:indexPath.section] == [updated hidesPodcastsInSection:indexPath.section]) {
            return NO;
        }
    }

    return YES;
}

- (void)showContent:(LWChannelGridContent *)updated
      itemsToDelete:(NSSet<NSIndexPath *> *)itemsToDelete
      itemsToInsert:(NSSet<NSIndexPath *> *)itemsToInsert
        itemsToMove:(NSDictionary<NSIndexPath *, NSIndexPath *> *)itemsToMove {
    self.showingAChange = YES;

    // Expanding and collapsing explains itself through the chevron, so it does without movement on request.
    let still = (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion
                 && [self areOnlyTogglingAtIndexPaths:itemsToDelete inContent:updated]
                 && [self areOnlyTogglingAtIndexPaths:itemsToInsert inContent:updated]);
    let onlyMoving = (itemsToDelete.count == 0 && itemsToInsert.count == 0);

    @weakify(self);
    dispatch_async(dispatch_get_main_queue(), ^{
        @strongify(self);

        void (^change)(void) = ^{
            @strongify(self);
            [self.collectionView deleteItemsAtIndexPaths:itemsToDelete];
            [self.collectionView insertItemsAtIndexPaths:itemsToInsert];

            // A podcast that stays but changes places travels there. Another order, a new follower or a
            // new activity does that without anybody arriving or leaving.
            for (NSIndexPath *from in itemsToMove) {
                [self.collectionView moveItemAtIndexPath:from toIndexPath:itemsToMove[from]];
            }
        };

        if (still) {
            [self replaceContent:updated withoutAnimatingChange:change];
            [self afterTheGridHasSettled:^{
                @strongify(self);
                [self finishShowingAChange];
            }];
            return;
        }

        // Nothing shrinks or grows here, so the end of the journey is the end of the change.
        if (onlyMoving) {
            self.content = updated;
            [self.collectionView.animator performBatchUpdates:change completionHandler:^(BOOL finished) {
                @strongify(self);
                [self afterTheGridHasSettled:^{
                    @strongify(self);
                    [self finishShowingAChange];
                }];
            }];
            [self updateHeaderViews];
            return;
        }

        // What a podcast that changes state should look like is decided in one place, because the two
        // sections and the ordinary case each want a different order of the same three movements.
        [self applyContent:updated
                departures:itemsToDelete
                  arrivals:itemsToInsert
                 otherwise:^{
            @strongify(self);

            // Through the animator, which is what makes the grid close the gap behind what left and
            // open one where the arrival belongs, rather than redrawing around them. It is safe here
            // and nowhere else: this runs only where the live section is neither arriving nor leaving,
            // so nothing else is moving at the same time. Measured against a travelling layout, an
            // animated batch update eases the row to a stop and then jumps it 33 points in a single
            // frame when the shorter of the two ends.
            [self.collectionView.animator performBatchUpdates:change completionHandler:nil];

        } completion:^{
            @strongify(self);
            [self finishShowingAChange];
        }];
    });
}

// What was noted whilst this change was being shown is worked out afresh rather than replayed, because
// the list it was noted against has moved on since.
- (void)finishShowingAChange {
    self.showingAChange = NO;
    let changeWaiting = self.changeWaiting;
    self.changeWaiting = NO;

    if (self.reloadWaiting) {
        self.reloadWaiting = NO;
        @weakify(self);
        [self closeOpenDetailViewThen:^{
            @strongify(self);
            [self reloadContent];
        }];
        return;
    }

    [self refreshShownPodcasts];
    if (changeWaiting) {
        [self showCurrentContent];
    }
}

/**
 Writes again whatever is on screen for a podcast that stayed where it is but changed underneath.

 The difference between two lists goes by identifier, so it leaves alone a podcast that gained or lost a
 registration, and one whose name and cover now come from another registration.
 */
- (void)refreshShownPodcasts {
    for (NSNumber *section in self.content.channels) {
        [self.content.channels[section] enumerateObjectsUsingBlock:^(LWChannel *channel, NSUInteger index, BOOL *stop) {
            let item = (LWChannelGridItem *)[self.collectionView itemAtIndexPath:[NSIndexPath indexPathForItem:index inSection:section.integerValue]];
            if (item && (item.channel != channel || item.shownLeader != channel.leader)) {
                [self showChannel:channel onItem:item];
            }
        }];
    }

    let openIndexPath = ((LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout).selectedIndexPath;
    let channels = self.content.channels[@(openIndexPath.section)];
    if (!openIndexPath || openIndexPath.item >= channels.count) {
        return;
    }

    let channel = channels[openIndexPath.item];
    let detailView = (LWChannelGridItemDetailView *)[self.collectionView supplementaryViewForElementKind:LWCollectionElementKindItemDetail atIndexPath:openIndexPath];
    if (![detailView isKindOfClass:LWChannelGridItemDetailView.class]) {
        return;
    }

    // The panel holds its podcast weakly, so nothing there means it was replaced by its group. A panel that
    // shows a different podcast belongs to a row on the move and is left alone.
    let samePodcast = (!detailView.channel || [detailView.channel isEqual:channel]);
    let day = [channel lastActivityDayWithLocale:NSLocale.currentLocale];
    let sameDay = (day == detailView.shownActivityDay || [day isEqualToString:detailView.shownActivityDay]);
    if (samePodcast && (detailView.channel != channel || detailView.shownLeader != channel.leader || !sameDay)) {
        detailView.channel = channel;
    }
}

/**
 Gives an item its podcast, cover included.

 @param channel The podcast to show.
 @param item    The item standing at its place.
 */
- (void)showChannel:(LWChannel *)channel onItem:(LWChannelGridItem *)item {
    item.channel = channel;
    [item.imageView setCoverOfChannel:channel
                              drawnAt:kGridItemWidth
                          placeholder:NSImage.channelPlaceholder
                             animated:YES];
}

/**
 Shrinks the items at these places away, and calls back once the last of them has gone.

 Whatever is on screen at those places is what shrinks: the list has not been told anything yet, so the
 podcast that has just changed state is still standing where it was.

 @param indexPaths Where the items are now.
 @param completion Run on the main thread once they have gone, or at once where there are none.
 */
- (void)popItemsOutAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths completion:(void (^)(void))completion {
    let views = NSMutableArray.new;
    for (NSIndexPath *indexPath in indexPaths) {
        let item = [self.collectionView itemAtIndexPath:indexPath];
        if (item.view) {
            [views addObject:item.view];
        }
    }

    if (views.count == 0) {
        completion();
        return;
    }

    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        // Left at the size it shrank to. What follows may take a moment, and an item springing back to
        // full size in the meantime is the one thing this was meant to avoid. The grid item puts itself
        // right again when it is next used, which is where a view comes back from the pool.
        completion();
    }];

    for (NSView *view in views) {
        view.wantsLayer = YES;
        [view.layer addAnimation:LWPopAnimation(view.bounds.size, NO) forKey:kLWGridItemPopAnimationKey];
    }
    [CATransaction commit];
}

/**
 Grows the items at these places out of their own middle.

 Run once the grid has finished making room for them, so each one arrives where it will stay.

 @param indexPaths Where the items are now.
 @param completion Run once the last of them has arrived, on the main thread. May be nil.
 */
- (void)popItemsInAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths completion:(void (^)(void))completion {
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{
        if (completion) {
            completion();
        }
    }];

    for (NSIndexPath *indexPath in indexPaths) {
        let view = [self.collectionView itemAtIndexPath:indexPath].view;
        if (!view) {
            continue;
        }

        view.wantsLayer = YES;
        view.layer.transform = CATransform3DIdentity;
        [view.layer addAnimation:LWPopAnimation(view.bounds.size, YES) forKey:kLWGridItemPopAnimationKey];
    }

    // Let go of in the same breath as the animations above, so the first frame anything is drawn in is
    // one where the item has its opacity back and no size yet.
    ((LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout).itemArrivingOutOfSight = nil;

    [CATransaction commit];
}

- (void)updateHeaderViews {
    for (NSInteger section = 0; section < LWActivitySectionCount; section++) {
        [self updateHeaderViewForSection:section];
    }
}

/// How many podcasts a content knows off air, collapsed or not.
- (NSUInteger)offlineCountOfContent:(LWChannelGridContent *)content {
    var count = (NSUInteger)0;
    for (NSInteger section = LWActivitySectionOnAir + 1; section < LWActivitySectionCount; section++) {
        count += [content countInSection:section];
    }

    return count;
}

/**
 Whether this change is one podcast crossing between the two lists where both ends can be seen.

 That is the change the two sequences in -applyContent:departures:arrivals:otherwise:completion: are
 drawn for, and each of them tells the grid about a single departure and a single arrival. A change
 that replaces whole lists reaches the same fork, because switching the segment to the subscribed
 podcasts empties the live section along with everything else. Taken through a sequence, every place
 the offline list lost would go untold, and a grid whose count disagrees with its list is one AppKit
 ends the app over.

 @param departures Where podcasts are leaving, in the list as it stands.
 @param arrivals   Where podcasts are arriving, in the list being put in place.
 @param updated    The content being put in place.

 A podcast that comes on air out of a collapsed section leaves no place behind, because the grid does
 not hold what is collapsed. There is one less off air, which tells it from a podcast that is new.

 Whilst the live section is collapsed no cover arrives in it or leaves it, so there is nothing for either
 sequence to carry and its heading comes and goes the ordinary way.

 @return YES where exactly one podcast arrives, the same one leaves another section, and one of the two is
         the live one.
 */
- (BOOL)isOnePodcastMovingFrom:(NSSet<NSIndexPath *> *)departures
                            to:(NSSet<NSIndexPath *> *)arrivals
                     inContent:(LWChannelGridContent *)updated {
    if (departures.count > 1 || arrivals.count != 1) {
        return NO;
    }

    let livePlace = ([updated countInSection:LWActivitySectionOnAir] > 0 ? arrivals : departures).anyObject;
    if (!livePlace || livePlace.section != LWActivitySectionOnAir) {
        return NO;
    }

    if (departures.count == 0) {
        return (updated.isGroupedByActivity
                && self.content.isGroupedByActivity
                && [self offlineCountOfContent:updated] < [self offlineCountOfContent:self.content]);
    }

    return departures.anyObject.section != arrivals.anyObject.section;
}

/**
 Takes a fresh list of channels and shows the difference as a movement.

 Three movements make up every change: what leaves shrinks away where it stands, the grid closes that
 gap and opens the one the arrival needs, and the arrival grows out of its new place. What differs
 between the cases is the order, and which of the three the grid does for itself.

 Ordinarily the grid does the middle one as a batch update, and the two ends are played around it.

 Where the last podcast still broadcasting goes off air it takes four movements: the podcast shrinks
 away, the section is carried up out of the window with its heading, the offline list opens a gap where
 the podcast belongs, and it grows out of that gap.

 Where the first one comes on air it takes four: it leaves the offline list, the grid closes up behind
 it, the room for the live section comes down, and it arrives up there.

 @param updated    The content to show.
 @param departures Where items are leaving, in the list as it stands now.
 @param arrivals   Where items are arriving, in the list being put in place.
 @param fallback   Makes room, for the ordinary case, by telling the grid what came and what went.
 @param completion Run once the last of the movements has finished, on the main thread.
 */
- (void)applyContent:(LWChannelGridContent *)updated
          departures:(NSSet<NSIndexPath *> *)departures
            arrivals:(NSSet<NSIndexPath *> *)arrivals
           otherwise:(nonnull void (^)(void))fallback
          completion:(void (^)(void))completion {
    let layout = (LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout;
    let liveBefore = [self.content countInSection:LWActivitySectionOnAir];
    let liveAfter = [updated countInSection:LWActivitySectionOnAir];

    @weakify(self);

    // Neither of the two cases below reloads the grid. A reload builds every visible item again, which
    // is a flicker in the middle of a movement, and there is nothing to rebuild: one podcast changed
    // lists and the layout has already carried it to where it goes. So the change is told as the single
    // insertion or deletion it is, without animating it, because the movement has happened by then.

    // The ordinary way, which is every change bar a podcast crossing between the two lists. It names
    // each place that changed, so it stands whatever the change is: one podcast, a segment switch that
    // empties both lists, or a list arriving where there was none. The sequences below tell the grid of
    // no other movement, so a podcast that passes another at the same moment takes this way as well.
    if ((liveBefore > 0) == (liveAfter > 0)
        || ![self isOnePodcastMovingFrom:departures to:arrivals inContent:updated]
        || ![self.content keepsOrderInContent:updated]) {
        [self popItemsOutAtIndexPaths:departures completion:^{
            @strongify(self);

            self.content = updated;
            fallback();
            [self updateHeaderViews];

            // After the grid has made room, so each arrival grows out of the place it will stay in.
            [self afterTheGridHasSettled:^{
                @strongify(self);
                [self popItemsInAtIndexPaths:arrivals completion:completion];
            }];
        }];

        return;
    }

    if (liveAfter == 0) {
        // The last one off air, in four steps and the mirror of the one below: it shrinks away where it
        // stood, the live section is carried up out of the window with its heading, the offline list
        // opens a gap where it belongs, and it grows out of that gap.
        let arrival = arrivals;
        let withoutTheArrival = self.content.contentWithoutLiveChannels;

        [self popItemsOutAtIndexPaths:departures completion:^{
            @strongify(self);

            [layout collapseLiveSectionWithCompletion:^{
                @strongify(self);

                // One turn later, because this runs from the display link that drove the section out of
                // the window, and a batch update started inside a layout pass is one AppKit aborts on.
                [self afterTheGridHasSettled:^{
                    @strongify(self);

                    // Out of the list first and only then back to where the flow layout wants it, both
                    // in the same turn. The other way round the grid is drawn once with the section
                    // standing in place again, because putting the offset back is what brings it into
                    // view whilst the list still holds it.
                    [self replaceContent:withoutTheArrival withoutAnimatingChange:^{
                        @strongify(self);
                        [self.collectionView deleteItemsAtIndexPaths:departures];
                    }];

                    [layout resetLiveSection];

                    self.content = updated;
                    [self.collectionView.animator performBatchUpdates:^{
                        [self.collectionView insertItemsAtIndexPaths:arrival];

                    } completionHandler:^(BOOL finished) {
                        @strongify(self);
                        [self updateHeaderViews];

                        [self afterTheGridHasSettled:^{
                            @strongify(self);
                            [self popItemsInAtIndexPaths:arrival completion:completion];
                        }];
                    }];
                }];
            }];
        }];

        return;
    }

    // The first one on air, in four steps. It shrinks away where it stood in the offline list, the grid
    // closes up behind it, the room for the live section comes down from above, and it grows out of its
    // place up there.
    let withoutTheDeparture = updated.contentWithoutLiveChannels;

    [self popItemsOutAtIndexPaths:departures completion:^{
        @strongify(self);

        // The offline list without it, which is what closes the gap. The live section is still empty
        // here, so nothing about this batch update touches it.
        self.content = withoutTheDeparture;

        [self.collectionView.animator performBatchUpdates:^{
            [self.collectionView deleteItemsAtIndexPaths:departures];

        } completionHandler:^(BOOL finished) {
            @strongify(self);
            [self updateHeaderViews];

            [layout revealLiveSectionWithChange:^{
                @strongify(self);

                // Into the list without a movement, and out of sight, so the room comes down empty and
                // the podcast arrives in it afterwards rather than riding down with it.
                layout.itemArrivingOutOfSight = arrivals.anyObject;
                [self replaceContent:updated withoutAnimatingChange:^{
                    @strongify(self);
                    [self.collectionView insertItemsAtIndexPaths:arrivals];
                }];

            } completion:^{
                @strongify(self);

                [self afterTheGridHasSettled:^{
                    @strongify(self);
                    [self popItemsInAtIndexPaths:arrivals completion:completion];
                }];
            }];
        }];
    }];
}

/**
 Tells the grid about a change without moving anything.

 Without the animator, AppKit first lays out what is pending and asks for podcasts at their old places. The
 new content therefore takes its place inside the update, because any earlier that question ends the app.

 @param content The content to show.
 @param change  Names the places that left, arrived or moved.
 */
- (void)replaceContent:(LWChannelGridContent *)content withoutAnimatingChange:(void (^)(void))change {
    @weakify(self);
    [self.collectionView performBatchUpdates:^{
        @strongify(self);
        self.content = content;
        change();
    } completionHandler:nil];
    [self updateHeaderViews];
}

// Anything asked of an item the moment its list was replaced finds no view yet, because the grid builds
// them on its next pass. One turn later there is something to take hold of.
- (void)afterTheGridHasSettled:(void (^)(void))work {
    dispatch_async(dispatch_get_main_queue(), work);
}

- (void)updateHeaderViewForSection:(NSUInteger)section {
    let indexPath = [NSIndexPath indexPathForItem:0 inSection:section];
    let header = (LWChannelGridSectionHeaderView *)[self.collectionView supplementaryViewForElementKind:NSCollectionElementKindSectionHeader atIndexPath:indexPath];
    if ([header isKindOfClass:LWChannelGridSectionHeaderView.class]) {
        [self configureHeaderView:header forIndexPath:indexPath];
    }
}

// Both the data source and every later update come through here, so a header that is built and one
// that is refreshed can never end up showing different things.
- (void)configureHeaderView:(LWChannelGridSectionHeaderView *)header forIndexPath:(NSIndexPath *)indexPath {
    @weakify(self);
    header.toggleHandler = ^{
        @strongify(self);
        [self toggleSection:indexPath.section];
    };
    [header showSection:indexPath.section ofContent:self.content expanded:![self.collapsedSections containsIndex:indexPath.section]];
}

/**
 Expands or collapses a section and remembers the choice.

 A panel open in that section or below it closes first, because the row it belongs to leaves or moves. One
 above stays where it is.

 @param section The value of `LWActivitySection` whose heading was clicked.
 */
- (void)toggleSection:(NSInteger)section {
    self.collapsedSections = [LWActivitySections sectionsAfterTogglingSection:section inCollapsed:self.collapsedSections defaults:self.defaults];

    // The chevron answers the click at once, even where a movement in hand has to finish first.
    [self updateHeaderViews];

    let openIndexPath = ((LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout).selectedIndexPath;
    if (!openIndexPath || openIndexPath.section < section) {
        [self showCurrentContent];
        return;
    }

    @weakify(self);
    [self closeOpenDetailViewThen:^{
        @strongify(self);
        [self showCurrentContent];
    }];
}

/**
 Stops the player where the registration it plays has gone off air.

 The registration that plays, not its podcast: another one of it can be on air, and one that ends beside the
 playing one is no reason to stop.

 @param channelId  The registration whose state changed.
 @param theChannel The podcast it belongs to, whether or not the grid shows it.
 */
- (void)stopPlayerIfChannelWithId:(NSString *)channelId hasEndedInPodcast:(LWChannel *)theChannel {
    let player = LWPlayer.sharedInstance;
    let registration = [theChannel memberWithId:channelId];
    if (registration && [player.currentChannel isEqual:registration] && !registration.isLive) {
        [player stop];
    }
}

// MARK: - Notifications

- (void)handlePushNotificationChannelStateUpdated:(NSNotification *)note {
    let userInfo = note.userInfo;

    let theChannelId = (NSString *)userInfo[kUserInfoChannelIdKey];
    let channelIndexPathOld = (NSIndexPath *)[self.content.channels indexPathForChannelWithId:theChannelId];

    let channelManager = LWChannelManager.sharedManager;
    if (!channelIndexPathOld) {
        // A podcast in a collapsed section has no place in the grid either and takes the same way.
        // A new podcast can arrive before publication. Join the fetch and respect both filters.
        if (!channelManager.liveChannels) return;
        @weakify(self);
        [channelManager refreshWithCompletion:^(NSError *error) {
            @strongify(self);
            [self stopPlayerIfChannelWithId:theChannelId hasEndedInPodcast:[channelManager podcastWithId:theChannelId]];
            if (error || ![channelManager channelWithId:theChannelId]) return;
            [self handleDidChangeChannelFilterCriteriaNotification:note];
        }];
        return;
    }
    let layout         = (LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout;
    let serialQueue    = dispatch_queue_create("work.layered.playable.serial-queue", DISPATCH_QUEUE_SERIAL);


    @weakify(self);
    [channelManager updateWithCompletion:^{
        dispatch_async(serialQueue, ^{
            @strongify(self);

            let theChannel = [channelManager channelWithId:theChannelId];
            if (channelManager.channelFilterCriteria == LWChannelFilterCriteriaSubscribed && ![PFUser.currentUser isSubscribedToChannel:theChannel]) {
                return;
            }


            void (^disableHandler)(void) = ^{
                @strongify(self);
                [self stopPlayerIfChannelWithId:theChannelId hasEndedInPodcast:theChannel];

                // The list is read but not put in place yet. Where this change empties the live section,
                // the stream that has gone offline has to stay in the grid until it has left the window.
                let channelIndexPathNew = [self.currentContent.channels indexPathForChannelWithId:theChannelId];

                // A channel that has left the list altogether has no place to invalidate, and a set
                // built around nothing raises rather than staying empty.
                if (channelIndexPathNew) {
                    let ctx = NSCollectionViewFlowLayoutInvalidationContext.new;
                    [ctx invalidateSupplementaryElementsOfKind:LWCollectionElementKindItemDetail
                                                  atIndexPaths:[NSSet setWithObject:channelIndexPathNew]];
                    [layout invalidateLayoutWithContext:ctx];
                }

                // The same route every other change takes, so a podcast that changes state is seen
                // leaving one list and arriving in the other rather than the grid being redrawn around
                // it. What is safe about it is that the difference is worked out from the two lists
                // themselves: AppKit counts the items before and after and aborts where a batch update
                // disagrees with them, which is what a hand-written single move against a list that
                // moved in several places would do.
                [self showCurrentContent];
            };

            dispatch_async(dispatch_get_main_queue(), ^{
                if (layout.selectedIndexPath) {
                    [self.collectionView.animator deselectItemsAtIndexPaths:[NSSet setWithArray:@[ layout.selectedIndexPath ]]];
                    [layout collapseDetailViewWithCompletion:^{
                        disableHandler();
                    }];
                }
                else {
                    disableHandler();
                }
            });
        });
    }];
}

// A podcast that gains or loses a follower can pass its neighbour, among the favorites and wherever the
// sections are sorted by followers. What is left is to show the ones that moved travelling to their new
// places.
- (void)handleChannelFollowerCountUpdatedNotification:(NSNotification *)note {
    [self showCurrentContent];
}

/**
 Shows which registrations form one podcast after the server's corrections changed that.

 An open panel stays open where no row moves. Where one does, it closes first, as it does for every other
 change of the list.

 @param note Posted by the shared manager on the main queue.
 */
- (void)handleCatalogDidRegroupNotification:(NSNotification *)note {
    if (!self.content) {
        return;
    }

    [self.content compareWithContent:self.currentContent completion:^(NSSet<NSIndexPath *> *itemsToDelete, NSSet<NSIndexPath *> *itemsToInsert, NSDictionary<NSIndexPath *, NSIndexPath *> *itemsToMove) {
        if (itemsToMove.count == 0 && itemsToDelete.count == 0 && itemsToInsert.count == 0) {
            [self showCurrentContent];
            return;
        }

        [self handleDidChangeChannelFilterCriteriaNotification:note];
    }];
}

// The list could not be fetched whilst the session was being refused, so it is fetched again now that
// there is one the server accepts.
- (void)handleUserSessionRecoveredNotification:(NSNotification *)note {
    @weakify(self);
    [LWChannelManager.sharedManager updateWithCompletion:^{
        @strongify(self);
        [self reloadContent];
    }];
}

// Every keystroke in the search field lands here, so the grid is rebuilt outright rather than through
// the insert and delete arithmetic the segment switch uses. That arithmetic assumes the two lists
// differ by whole entries, which stops being true once an arbitrary filter reorders what is left.
- (void)handleDidChangeChannelSearchTermNotification:(NSNotification *)note {
    @weakify(self);
    let reloadHandler = ^{
        @strongify(self);
        [self reloadContent];
    };

    [self closeOpenDetailViewThen:reloadHandler];
}

- (BOOL)collapseOpenDetailView {
    return [self closeOpenDetailViewThen:nil];
}

// Anything that changes which channels are on screen has to close an open detail view first. It
// belongs to an item that may be about to move or vanish, and the layout would go on animating
// against an index path that no longer points at anything.
//
// Deselecting and collapsing are two separate things: the selection belongs to the collection view and
// the expanded height to the layout, so both are told rather than one being left to follow the other.
- (BOOL)closeOpenDetailViewThen:(void (^)(void))handler {
    let layout = (LWChannelGridFlowLayout *)self.collectionView.collectionViewLayout;
    if (!layout.selectedIndexPath) {
        if (handler) {
            handler();
        }
        return NO;
    }

    [self.collectionView deselectAll:self];
    [layout collapseDetailViewWithCompletion:handler];

    return YES;
}

- (void)handleDidChangeChannelFilterCriteriaNotification:(NSNotification *)note {
    @weakify(self);
    let transitionHandler = ^{
        @strongify(self);
        [self showCurrentContent];
    };

    [self closeOpenDetailViewThen:transitionHandler];
}

// MARK: - NSCollectionViewDelegate

- (void)collectionView:(NSCollectionView *)collectionView didSelectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths {
    let layout = collectionView.collectionViewLayout;
    let selectedIndexPath = indexPaths.allObjects.firstObject;
    [layout expandDetailViewAtIndexPath:selectedIndexPath completion:nil];
}

- (void)collectionView:(NSCollectionView *)collectionView didDeselectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths {
    [collectionView.collectionViewLayout collapseDetailViewWithCompletion:nil];
}

// A section with nothing in it has nothing to count, so it carries no header at all rather than one
// announcing a nought. Where the live section is on its way out it still has its stream, and so still
// its header, which is what lets the two leave together.
- (NSSize)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)collectionViewLayout referenceSizeForHeaderInSection:(NSInteger)section {
    if ([self.content countInSection:section] == 0) {
        return NSZeroSize;
    }

    return NSMakeSize(CGFLOAT_MAX, kSectionHeaderHeight);
}

// An empty or collapsed section takes no room between its neighbors. The live one keeps its own whilst
// nothing is live, because its movements in and out of the window are measured against it.
- (NSEdgeInsets)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)collectionViewLayout insetForSectionAtIndex:(NSInteger)section {
    let nothingIsLive = (section == LWActivitySectionOnAir && [self.content countInSection:section] == 0);
    if (!nothingIsLive && self.content.channels[@(section)].count == 0) {
        return NSEdgeInsetsZero;
    }

    return ((LWChannelGridFlowLayout *)collectionViewLayout).sectionInset;
}

// MARK: - NSCollectionViewDataSource

- (NSInteger)collectionView:(NSCollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.content.channels[@(section)].count;
}

- (NSInteger)numberOfSectionsInCollectionView:(NSCollectionView *)collectionView {
    return self.content.channels.count;
}

- (NSView *)collectionView:(NSCollectionView *)collectionView viewForSupplementaryElementOfKind:(NSString *)elementKind atIndexPath:(NSIndexPath *)indexPath {
    // Section Header
    if ([elementKind isEqualToString:NSCollectionElementKindSectionHeader]) {
        let header = (LWChannelGridSectionHeaderView *)[collectionView makeSupplementaryViewOfKind:elementKind withIdentifier:kHeaderIdentifier forIndexPath:indexPath];
        [self configureHeaderView:header forIndexPath:indexPath];
        return header;
    }

    // Channel Detail
    else if ([elementKind isEqualToString:LWCollectionElementKindItemDetail]) {
        // Asked for before anything else, and handed back whatever happens. AppKit checks that what it
        // gets is a view it prepared itself and raises otherwise, and a raise inside a layout pass ends
        // the app rather than being reported.
        LWChannelGridItemDetailView *detailedView = (LWChannelGridItemDetailView *)[collectionView makeSupplementaryViewOfKind:elementKind withIdentifier:kItemDetailViewIdentifier forIndexPath:indexPath];

        // The layout keeps its own note of which row is open and asks for that row's detail on its next
        // pass, which can be after the podcast has left the list: a stream going off air whilst its
        // detail stands open is exactly that. There is nothing to show then, and an array asked for a
        // row that is no longer there raises.
        let channels = self.content.channels[@(indexPath.section)];
        if (indexPath.item >= channels.count) {
            return detailedView;
        }

        detailedView.channel  = channels[indexPath.item];
        detailedView.delegate = self;

        [detailedView bind:LWSelectedItemFrameKeyPath
                  toObject:collectionView.collectionViewLayout
               withKeyPath:LWSelectedItemFrameKeyPath
                   options:(@{ NSContinuouslyUpdatesValueBindingOption : @(YES) })];

        return detailedView;
    }

    return NSView.new;
}

- (NSCollectionViewItem *)collectionView:(NSCollectionView *)collectionView itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath {
    let theChannel = [self.content.channels[@(indexPath.section)] objectAtIndex:indexPath.item];

    let item = (LWChannelGridItem *)[collectionView makeItemWithIdentifier:kItemIdentifier forIndexPath:indexPath];
    item.delegate = self;

    // Built with no size at all where its arrival is still to come. Hiding it afterwards is too late:
    // the grid builds an item on its next pass and would draw it once at full size before anything
    // could reach it.
    [self showChannel:theChannel onItem:item];

    return item;
}

// MARK: - LWChannelGridItemDelegate

- (void)handlePlayPauseActionForGridItem:(LWChannelGridItem *)gridItem {
    [LWPlayer.sharedInstance setupPlayerWithChannel:gridItem.channel];
}

- (void)handleSubscribeActionForGridItem:(LWChannelGridItem *)gridItem {
    [PFUser.currentUser toggleSubscriptionForChannel:gridItem.channel];
}

// MARK: - LWChannelGridItemDetailViewDelegate

- (void)gridItemDetailViewShouldClose:(LWChannelGridItemDetailView *)detailView {
    [self collapseOpenDetailView];
}

@end
