#import "LWCarPlayController.h"
#import "LWAppLanguage.h"
#import "LWArtworkLoader.h"
#import "Macros.h"
@import CarPlay;

/// One interface controller and two stable list roots belong to a single CarPlay connection.
@interface LWCarPlayTemplates : NSObject <LWCarPlayPresenting>
/// Retained while the scene can present the system's Now Playing template.
@property (nonatomic, strong) CPInterfaceController *interfaceController;
/// First tab for all eligible podcasts, initially empty.
@property (nonatomic, strong) CPListTemplate *live;
/// Second tab for the listener's eligible podcasts, initially empty.
@property (nonatomic, strong) CPListTemplate *favorites;
/// False except during the transition to the shared template.
@property (nonatomic) BOOL pushing;
@end

@implementation LWCarPlayTemplates

/// Returns the current system limit independently of the size of the catalog.
- (NSUInteger)maximumItemCount {
    return CPListTemplate.maximumItemCount;
}

/// The leading image must fit the current list template in points.
- (CGSize)maximumImageSize { return CPListItem.maximumImageSize; }

/// The car can have a different screen scale from the connected phone.
- (CGFloat)displayScale { return self.interfaceController.carTraitCollection.displayScale; }

- (void)updateItems:(NSArray<CPListItem *> *)items favoritesOnly:(BOOL)favoritesOnly emptyTitle:(NSString *)title {
    /// Updating sections keeps the tab and its navigation stack in place.
    CPListTemplate *list = favoritesOnly ? self.favorites : self.live;
    list.emptyViewTitleVariants = @[title];
    [list updateSections:items.count ? @[[[CPListSection alloc] initWithItems:items]] : @[]];
}

/**
 Renames both tabs in place, so an open Now Playing screen stays where it is.
 @param note The phone selected another app language.
 */
- (void)languageChanged:(NSNotification *)note {
    self.live.tabTitle = NSLocalizedString(@"Live", @"Broadcast state");
    self.favorites.tabTitle = NSLocalizedString(@"Favorites", @"Followed podcasts tab");
    CPTemplate *root = self.interfaceController.rootTemplate;
    if ([root isKindOfClass:CPTabBarTemplate.class]) [(CPTabBarTemplate *)root updateTemplates:@[self.live, self.favorites]];
}

- (void)showNowPlaying {
    /// The system can also present this instance from its own Now Playing button.
    CPNowPlayingTemplate *nowPlaying = CPNowPlayingTemplate.sharedTemplate;
    if (self.pushing || self.interfaceController.topTemplate == nowPlaying) return;
    self.pushing = YES;
    /// A late completion must not retain an interface after disconnection.
    __weak typeof(self) weakSelf = self;
    [self.interfaceController pushTemplate:nowPlaying animated:YES completion:^(BOOL success, NSError *error) {
        weakSelf.pushing = NO;
        if (!success) LWLogError(@"CarPlay could not show Now Playing (%ld).", (long)error.code);
    }];
}

@end

@implementation LWCarPlayController (Templates)

+ (instancetype)connectToInterfaceController:(CPInterfaceController *)interfaceController
                                     catalog:(LWChannelManager *)catalog
                                 userManager:(LWUserManager *)users
                                   favorites:(LWPodcastFavorites *)favorites
                                      player:(LWLivePlayer *)player
                            selectionTimeout:(NSTimeInterval)selectionTimeout
                                  completion:(void (^)(BOOL, NSError *))completion {
    /// The system inherits each tab's title from its list template.
    LWCarPlayTemplates *display = LWCarPlayTemplates.new;
    display.interfaceController = interfaceController;
    display.live = [[CPListTemplate alloc] initWithTitle:NSLocalizedString(@"Live", @"Broadcast state") sections:@[]];
    display.favorites = [[CPListTemplate alloc] initWithTitle:NSLocalizedString(@"Favorites", @"Followed podcasts tab") sections:@[]];
    [NSNotificationCenter.defaultCenter addObserver:display selector:@selector(languageChanged:) name:LWAppLanguageDidChangeNotification object:nil];
    /// Exceeding the entitlement's tab limit raises an exception.
    NSArray<CPListTemplate *> *tabs = @[display.live, display.favorites];
    if (CPTabBarTemplate.maximumTabCount < (NSInteger)tabs.count) {
        completion(NO, nil);
        return nil;
    }
    /// Publish existing rows before presenting the root, including on reconnection.
    LWCarPlayController *controller = [[self alloc] initWithCatalog:catalog userManager:users favorites:favorites player:player
                                                     artworkLoader:LWArtworkLoader.shared presentation:display
                                                  selectionTimeout:selectionTimeout];
    /// A failed presentation cannot keep receiving catalog changes.
    __weak LWCarPlayController *weakController = controller;
    [interfaceController setRootTemplate:[[CPTabBarTemplate alloc] initWithTemplates:tabs] animated:NO
                              completion:^(BOOL success, NSError *error) {
        if (!success) [weakController disconnect];
        completion(success, error);
    }];
    return controller;
}

@end
