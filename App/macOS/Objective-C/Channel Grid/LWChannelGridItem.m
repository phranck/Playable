//
//  Created by Frank Gregor on 28/02/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

#import "LWApplicationDelegate.h"

#import "LWChannelGridItem.h"
#import "LWChannelGridItemView.h"
#import "LWChannelGridItemControlView.h"
#import "LWChannel.h"
#import "LWChannel+Convenience.h"

#import "LWPlayerView.h"
#import "LWPlayerViewController.h"
#import "LWPlayerPlayPauseButton.h"

#import "NSButton+Tools.h"
#import "NSColor+Playable.h"
#import "NSImage+Playable.h"
#import "NSImageView+Playable.h"
#import "NSFont+Playable.h"
#import "NSString+Playable.h"
#import "PFUser+Playable.h"



@interface LWChannelGridItem () <NSCollectionViewElement>
@property (nonatomic, readonly) LWChannelGridItemView *contentView;
@property (nonatomic, strong) NSTrackingArea *tracker;
@property (nullable, nonatomic, strong) LWChannel *shownLeader;
@end

@implementation LWChannelGridItem

- (void)loadView {
    self.view = LWChannelGridItemView.new;
}

- (void)viewDidLoad {
    [self setupNotifications];

    [super viewDidLoad];
}

- (void)viewDidAppear {
    [super viewDidAppear];

    [self installHoverTrackingArea];
    self.contentView.trackingAreaEnabled = YES;
}

- (void)viewWillDisappear {
    [super viewWillDisappear];

    [self removeHoverTrackingArea];
}

- (void)dealloc {
    LWLogInfo(@"dealloc");
    [NSNotificationCenter.defaultCenter removeObserver:self];
    self.channel = nil;
    [self removeHoverTrackingArea];
}

- (void)prepareForReuse {
    [super prepareForReuse];

    // A view that shrank away or was held back when its podcast changed lists comes back from the pool
    // in that state, so whatever the grid did to it is undone here rather than where it was done.
    [self.view.layer removeAnimationForKey:kLWGridItemPopAnimationKey];
    self.view.layer.transform = CATransform3DIdentity;
    self.view.hidden = NO;

    self.selected = NO;
    self.highlightState = NSCollectionViewItemHighlightNone;
    self.channel = nil;
    [self.imageView beginCoverRequest];
    [self presentOverlay:NO];

    // Live scrolling switches this off for every item on screen. An item that is recycled whilst it
    // is off starts its next life unable to show the overlay at all.
    self.contentView.trackingAreaEnabled = YES;
}

// MARK: - Hover Tracking

// NSTrackingInVisibleRect hands the rect to AppKit, which keeps it on the view's visible area through
// every resize, scroll and reuse. The rect argument is ignored and passing one measured at
// -viewDidAppear froze the tracked region at whatever the container happened to be before Auto Layout
// had run, which for a freshly dequeued item is nothing at all.
//
// NSTrackingAssumeInside is deliberately absent. It tells AppKit the pointer already sits inside and
// to hold -mouseEntered: back until it has left once, and the pointer resting on the grid whilst it
// scrolls or reloads is exactly the case where the overlay then never appeared.
- (void)installHoverTrackingArea {
    [self removeHoverTrackingArea];

    self.tracker = [[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                options:(NSTrackingActiveInKeyWindow | NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect)
                                                  owner:self
                                               userInfo:nil];
    [self.contentView.imageContainer addTrackingArea:self.tracker];
}

- (void)removeHoverTrackingArea {
    if (!self.tracker) {
        return;
    }

    [self.contentView.imageContainer removeTrackingArea:self.tracker];
    self.tracker = nil;
}

// MARK: - Setup UI

- (void)setupNotifications {
    let nc = NSNotificationCenter.defaultCenter;
    [nc addObserver:self selector:@selector(handleChannelSubscriptionUpdatedNotification:)      name:LWChannelSubscriptionUpdatedNotification object:nil];
    [nc addObserver:self selector:@selector(handlePushNotificationChannelStateUpdated:)         name:LWPushNotificationChannelStateUpdated object:nil];
    [nc addObserver:self selector:@selector(handlePushNotificationChannelListenerCountUpdated:) name:LWPushNotificationChannelListenerCountUpdated object:nil];
    [nc addObserver:self selector:@selector(handleChannelCountUpdated:)                         name:LWChannelFollowerCountUpdatedNotification object:nil];
    [nc addObserver:self selector:@selector(handleLogInSuccessNotification:)                    name:LWLogInSuccessNotification object:nil];
    [nc addObserver:self selector:@selector(handleLogOutNotification:)                          name:LWLogOutNotification object:nil];
    [nc addObserver:self selector:@selector(handleScrollViewWillStartLiveScrollNotification:)   name:NSScrollViewWillStartLiveScrollNotification object:nil];
    [nc addObserver:self selector:@selector(handleScrollViewDidEndLiveScrollNotification:)      name:NSScrollViewDidEndLiveScrollNotification object:nil];
}

// MARK: - Event Handling

- (void)mouseEntered:(NSEvent *)event {
    let appDelegate = (LWApplicationDelegate *)NSApp.delegate;
    let playerView = (LWPlayerView *)appDelegate.playerViewController.view;
    let hoverPoint = event.locationInWindow;

    if (!NSPointInRect(hoverPoint, playerView.frame)) {
        [self presentOverlay:YES];
    }
}

- (void)mouseExited:(NSEvent *)event {
    [self presentOverlay:NO];
}

// Where the pointer is now, rather than where an event said it was. Asked after the sharing menu has
// closed, which can be long after the pointer left, so the event that took it away is no help.
- (BOOL)isPointerOverItem {
    let window = self.view.window;
    if (!window) return NO;

    let inWindow = [window convertPointFromScreen:NSEvent.mouseLocation];
    let inView = [self.view convertPoint:inWindow fromView:nil];

    return NSPointInRect(inView, self.view.bounds);
}

- (void)mouseUp:(NSEvent *)event {
    if (event.type == NSEventTypeLeftMouseUp && self.isSelected) {
        [self.collectionView deselectAll:self];
    }
    else {
        [super mouseUp:event];
    }
}

// MARK: - Notifications

// The badge answers immediately and the label waits, because the two read different things. Whether
// this podcast is subscribed stands in the signed-in user and is already changed by the time this
// notification arrives, whilst how many people follow it is counted on the server and is only right
// once the channel has been fetched back.
- (void)handleChannelSubscriptionUpdatedNotification:(NSNotification *)note {
    [self updateSubscriptionBadgeAnimated:YES];

    // Leaving a podcast can take it out of several registrations, and each has a count of its own.
    let channel = self.channel;
    for (LWChannel *member in channel.members) {
        [self fetchMember:member ofChannel:channel completion:nil];
    }
}

/**
 Fetches one registration back and writes the status line again.

 The podcast takes the answer up itself, because which registration leads and which one is on air can
 follow from it. An answer that arrives after the item was given another podcast still reaches the one it
 was asked for.

 @param member     The registration to fetch.
 @param channel    The podcast it belongs to.
 @param completion Run on the main thread after a successful answer, whilst the item still shows this podcast.
                   May be nil.
 */
- (void)fetchMember:(LWChannel *)member ofChannel:(LWChannel *)channel completion:(void (^)(void))completion {
    @weakify(self);
    [member.parseObject fetchInBackgroundWithBlock:^(PFObject *object, NSError *error) {
        @strongify(self);
        if (object && !error && [channel memberWithId:object.objectId]) {
            [channel adoptObject:object];
        }
        if (self.channel != channel) {
            return;
        }

        [self updateChannelStatusLabel];
        if (completion) {
            completion();
        }
    }];
}

// Subscriptions belong to whoever is signed in, so signing in or out changes which podcasts carry the
// badge without any of them changing.
- (void)handleLogInSuccessNotification:(NSNotification *)note {
    [self updateSubscriptionBadgeAnimated:YES];
}

- (void)handleLogOutNotification:(NSNotification *)note {
    [self updateSubscriptionBadgeAnimated:YES];
}

- (void)handleScrollViewWillStartLiveScrollNotification:(NSNotification *)note {
    [self presentOverlay:NO];
    self.contentView.trackingAreaEnabled = NO;
}

- (void)handleScrollViewDidEndLiveScrollNotification:(NSNotification *)note {
    self.contentView.trackingAreaEnabled = YES;
}

// MARK: - Push Notifications

- (void)handlePushNotificationChannelStateUpdated:(NSNotification *)note {
    let member = [self.channel memberWithId:note.userInfo[kUserInfoChannelIdKey]];
    if (!member) {
        return;
    }

    @weakify(self);
    [self fetchMember:member ofChannel:self.channel completion:^{
        @strongify(self);
        [self updateStateBadgeAnimated:YES];
        self.contentView.trackingAreaEnabled = YES;
    }];
}

// Nothing is fetched here. The count arrived over the live connection and the manager has already put
// it into the channel, so the label only has to be written again. Asking the server would cost a round
// trip to be told what is already known, and would show the older figure whenever it answered late.
//
// One method for both counts, because the label shows whichever of them belongs to the state the
// podcast is in, and it works that out for itself.
- (void)handlePushNotificationChannelListenerCountUpdated:(NSNotification *)note {
    [self handleChannelCountUpdated:note];
}

- (void)handleChannelCountUpdated:(NSNotification *)note {
    if (![self.channel memberWithId:note.userInfo[kUserInfoChannelIdKey]]) {
        return;
    }

    [self updateChannelStatusLabel];
}

// MARK: - Custom Accessors

- (LWChannelGridItemView *)contentView {
    return (LWChannelGridItemView *)self.view;
}

- (NSImageView *)imageView {
    return self.contentView.imageView;
}

- (void)setChannel:(LWChannel *)channel {
    _channel = channel;
    self.shownLeader = channel.leader;
    [self updateSubscriptionBadgeAnimated:NO];
    [self updateStateBadgeAnimated:NO];

    if (_channel) {
        [self updateChannelNameLabel];
        [self updateChannelStatusLabel];

        // Only there whilst the pointer rests on the item, which can be when its podcast is regrouped.
        self.contentView.controlView.channel = channel;
    }
}

// MARK: - Private Helper

- (void)updateChannelNameLabel {
    self.contentView.textField.attributedStringValue = [self attributedStringForChannel:self.channel];
}

// Asked for a channel of nil as well, because a recycled item would otherwise go on showing the badge
// of the podcast it held before until the next one arrives.
- (void)updateSubscriptionBadgeAnimated:(BOOL)animated {
    let isSubscribed = [PFUser.currentUser isSubscribedToChannel:self.channel];

    [self.contentView setSubscriptionBadgeVisible:isSubscribed animated:animated];
}

// Asked for a channel of nil as well, for the same reason as the badge above.
- (void)updateStateBadgeAnimated:(BOOL)animated {
    [self.contentView setChannelState:(self.channel ? self.channel.state : LWChannelStateUndefined) animated:animated];
}

// The state is on the cover now, so this line carries the count alone rather than saying it twice.
- (void)updateChannelStatusLabel {
    if (self.channel.isLive) {
        let listenerCountFormat = (self.channel.listenerCount == 1 ? [NSString listenerCountSingularFormatString] : [NSString listenerCountPluralFormatString]);
        self.contentView.channelStatusLabel.stringValue = [NSString stringWithFormat:listenerCountFormat, self.channel.listenerCount];
    }
    else {
        let followerCountFormat = (self.channel.followerCount == 1 ? [NSString followerCountSingularFormatString] : [NSString followerCountPluralFormatString]);
        self.contentView.channelStatusLabel.stringValue = [NSString stringWithFormat:followerCountFormat, self.channel.followerCount];
    }
}

- (void)presentOverlay:(BOOL)mouseEnter {
    if (!self.contentView.trackingAreaEnabled) {
        return;
    }

    @weakify(self);

    if (mouseEnter) {
        [self updateSubscriptionBadgeAnimated:NO];

        let player = LWPlayer.sharedInstance;
        BOOL channelIsPlaying = ([self.channel memberWithId:player.currentChannel.channelId] && (player.status == LWPlayerStatusPlaying || player.status == LWPlayerStatusWaiting));

        let controlView = LWChannelGridItemControlView.new;
        controlView.channel = self.channel;
        controlView.playPauseButton.state = NSControlStateValueOff;
        controlView.playPauseButton.state = (channelIsPlaying ? NSControlStateValueOn : NSControlStateValueOff);
        controlView.playPauseButton.actionHandler = ^(__kindof LWBaseButton *actionButton) {
            @strongify(self);
            if ([self.delegate respondsToSelector:@selector(handlePlayPauseActionForGridItem:)]) {
                [self.delegate handlePlayPauseActionForGridItem:self];
            }
        };

        controlView.subscribeButton.actionHandler = ^(NSButton *actionButton) {
            @strongify(self);
            if ([self.delegate respondsToSelector:@selector(handleSubscribeActionForGridItem:)]) {
                [self.delegate handleSubscribeActionForGridItem:self];
            }
        };

        // The overlay outlives the pointer leaving whilst the sharing menu is open, so the menu closing
        // is the moment to ask again where the pointer is. Coming back over the card in the meantime
        // means it stays, which is what somebody who changed their mind expects.
        controlView.shareMenuDidCloseHandler = ^{
            @strongify(self);
            if (!self.isPointerOverItem) {
                [self presentOverlay:NO];
            }
        };

        self.contentView.controlView = controlView;
        [self.contentView.imageContainer addSubview:self.contentView.controlView];
    }
    else {
        // Reaching the sharing menu means leaving the card it hangs off, and taking the overlay away
        // takes the button the menu is anchored to with it, which closes the menu the moment somebody
        // moves towards it. The menu closing asks to come back here.
        if (self.contentView.controlView.isShowingShareMenu) {
            return;
        }

        [self.contentView.controlView removeFromSuperview];
        self.contentView.controlView = nil;
    }
    [self.contentView setNeedsUpdateConstraints:YES];


    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.15;

        @strongify(self);
        self.contentView.controlView.animator.alphaValue = (mouseEnter ? 1.0 : 0.0);
        self.contentView.imageView.animator.alphaValue   = (mouseEnter ? 0.55 : 1.0);

    } completionHandler:nil];
}

- (NSAttributedString *)attributedStringForChannel:(LWChannel *)channel {
    NSParameterAssert(channel);

    let channelNameAttributes = @{
        NSForegroundColorAttributeName: (self.selected ? NSColor.labelColor: NSColor.controlTextColor),
        NSFontAttributeName: [NSFont fontWithName:NSFont.playableRegularFontName size:14.0]
    };

    NSMutableParagraphStyle *style = [NSParagraphStyle.defaultParagraphStyle mutableCopy];
    style.alignment = NSTextAlignmentCenter;

    let textAlignmentAttributes = @{
        NSParagraphStyleAttributeName: style
    };

    let result = [[NSMutableAttributedString alloc] initWithString:channel.name attributes:channelNameAttributes];
    [result addAttributes:textAlignmentAttributes range:NSMakeRange(0, result.length)];

    return result;
}

@end
