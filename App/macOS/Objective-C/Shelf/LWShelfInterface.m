//
//  LWShelfInterface.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWShelfInterface.h"
#import "LWAirPlayBrowser.h"
#import "LWAirPlaySpeakerSearch.h"
#import "LWAppLanguage.h"
#import "LWChannelManager.h"
#import "LWCoverPalette.h"
#import "LWPlayer.h"
#import "LWPlayerHost.h"
#import "LWPodcastLibrary.h"
#import "LWShelfCatalog.h"
#import "LWShelfCommands.h"
#import "LWShelfPages.h"
#import "LWShelfPlayer.h"
#import "LWShelfSettings.h"
#import "LWShelfSound.h"
#import "LWShelfView.h"
#import "LWShelfWindow.h"
#import "Macros.h"
#import "NSApplication+MainMenu.h"
#import "NSView+Playable.h"

/// How long the search looks before it says that there is no speaker, in seconds.
static const NSTimeInterval kSearchPatience = 2;
/// The name the window keeps its place under.
static NSString *const kWindowName = @"Shelf";

@interface LWShelfInterface ()
@property (nonatomic, strong) id<LWShelfSource> source;
@property (nonatomic, strong) LWShelfSettings *settings;
@property (nonatomic, strong) LWShelfPlayer *player;
@property (nonatomic, strong) LWShelfSound *sound;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, strong) LWShelfView *shelf;
@property (nonatomic, strong) LWShelfPages *pages;
@property (nonatomic, readwrite) LWShelfCommands *commands;
@property (nonatomic, strong, nullable) LWPodcastLibrary *library;
/// The podcast that opens as soon as it is known.
@property (nonatomic, copy, nullable) NSString *awaitedPodcast;
@end

@implementation LWShelfInterface {
    /// Whether the listener knows that an older version of the app was started again.
    BOOL _hasToldNewer;
}

- (instancetype)initWithWindow:(LWShelfWindow *)window source:(id<LWShelfSource>)source settings:(LWShelfSettings *)settings
                        player:(LWShelfPlayer *)player sound:(LWShelfSound *)sound defaults:(NSUserDefaults *)defaults {
    if (!(self = [super init])) return nil;

    _window = window;
    _source = source;
    _settings = settings;
    settings.sorting = [[LWShelfSorting alloc] initWithDefaults:defaults];
    _player = player;
    _sound = sound;
    _defaults = defaults;
    _host = [[LWPlayerHost alloc] initWithPlayer:player sound:sound defaults:defaults];
    @weakify(self);
    _host.showsShelf = ^{ @strongify(self); [self show:nil]; };
    [self build];

    let center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(rebuild) name:LWAppLanguageDidChangeNotification object:nil];
    [center addObserver:self selector:@selector(openAwaitedPodcast) name:LWShelfSourceDidChangeNotification object:source];
    for (NSNotificationName name in @[NSWindowWillCloseNotification, NSWindowWillMiniaturizeNotification]) {
        [center addObserver:self selector:@selector(stopWaiting) name:name object:window];
    }
    window.listenerDidAct = ^{ @strongify(self); [self stopWaiting]; };
    return self;
}

+ (instancetype)interfaceOfApp {
    let defaults = NSUserDefaults.standardUserDefaults;
    let transport = LWPlayer.sharedInstance;
    let users = LWUserManager.sharedManager;
    let library = LWPodcastLibrary.sharedLibrary;
    let source = [[LWShelfCatalog alloc] initWithCatalog:LWChannelManager.sharedManager users:users player:transport library:library
                                                     palette:LWCoverPalette.sharedPalette defaults:defaults];
    transport.library = library;
    [library start];
    [source watchConnection];
    let search = [[LWAirPlaySpeakerSearch alloc] initWithPatience:kSearchPatience browserFactory:^{ return LWAirPlayBrowser.new; }];
    let settings = [[LWShelfSettings alloc] initWithDefaults:defaults system:LWSettingsSystem.new users:users];
    settings.transfer = [[LWSubscriptionTransfer alloc] initWithLibrary:library catalog:LWChannelManager.sharedManager users:users];
    LWShelfInterface *interface = [[self alloc] initWithWindow:[[LWShelfWindow alloc] initWithShelf:NSView.new autosaveName:kWindowName]
                                                       source:source
                                                     settings:settings
                                                       player:[[LWShelfPlayer alloc] initWithPlayer:transport clock:^{ return CACurrentMediaTime(); }]
                                                        sound:[[LWShelfSound alloc] initWithPlayer:transport search:search defaults:defaults]
                                                     defaults:defaults];
    interface.library = library;
    return interface;
}

/// Whoever opens the window learns that the episodes of before could not be read.
- (void)setLibrary:(LWPodcastLibrary *)library {
    let center = NSNotificationCenter.defaultCenter;
    _library = library;
    [center addObserver:self selector:@selector(tellDamage) name:LWPodcastLibraryDidChangeNotification object:library];
    [center addObserver:self selector:@selector(tellDamage) name:NSWindowDidChangeOcclusionStateNotification object:self.window];
    [self tellDamage];
}

- (void)tellDamage {
    if (!self.window.isVisible) return;
    if (self.library.isNewer && !_hasToldNewer) {
        _hasToldNewer = YES;
        [self.shelf tell:NSLocalizedString(@"A newer version of Playable made the list of your episodes. Update Playable to see them again.", @"Notice after an older version was started again")];
    }
    if (!self.library.damagedFile) return;

    [self.library forgetDamagedFile];
    [self.shelf tell:NSLocalizedString(@"The list of your episodes was damaged. Playable reads it again.", @"Notice after the database had to be put aside")];
}

// MARK: - Building

/// Puts a new shelf into the window, open where the last one was, and new commands into the menu bar.
- (void)build {
    let last = self.shelf;
    [last returnCarriedBook];
    let shelf = [[LWShelfView alloc] initWithSource:self.source];
    shelf.sorting = self.settings.sorting;
    shelf.frame = self.window.contentView.bounds;
    let pages = [LWShelfPages fillShelf:shelf source:self.source defaults:self.defaults after:self.pages];
    let settings = self.settings;
    [shelf setContentProvider:^{ return [settings makeView]; } forPage:LWShelfPageSettings];
    shelf.willSignIn = ^{ [settings chooseAccount]; };
    shelf.willImport = ^{ [settings chooseImport]; };
    if (last) {
        shelf.prefersNoMotion = last.prefersNoMotion;
        [self open:last.state in:shelf];
    }

    // The keyboard and VoiceOver leave the old shelf before it goes.
    self.window.contentView = NSView.new;
    self.shelf = shelf;
    self.pages = pages;
    [self.host enterShelf:shelf];
    self.window.contentView = shelf;
    [shelf desaturateWhilstWindowIsInactive];
    self.window.initialFirstResponder = shelf;
    self.commands = [[LWShelfCommands alloc] initWithWindow:self.window source:self.source];
    self.commands.player = self.host;
    [NSApp populateMainMenuForShelf:self];
}

/// Opens in a new shelf what is open in another one.
- (void)open:(LWShelfState *)state in:(LWShelfView *)shelf {
    if (state.suggestions) [shelf suggest:state.suggestions];
    let behind = state.pageBehind;
    if (behind && shelf.state.openPage != behind) [shelf togglePage:behind];
    if (state.openEpisode) [shelf openEpisode:state.openEpisode ofPodcast:state.openBook.identifier];
    else if (behind) [shelf openBookFromPage:state.openBook.identifier];
    else if (state.openBook) [shelf toggleBook:state.openBook.identifier];
    else if (shelf.state.openPage != state.openPage) [shelf togglePage:state.openPage ?: shelf.state.openPage];
}

- (void)rebuild {
    let focus = [self pathOfFocus];
    [self build];
    [self.window makeFirstResponder:[self viewAtPath:focus]];
}

/// The way from the shelf to what has the focus, as the place of each view among its neighbors.
- (NSArray<NSNumber *> *)pathOfFocus {
    id owner = self.window.firstResponder;
    // The window lends one editor to every field, so the field itself is meant.
    if ([owner isKindOfClass:NSText.class] && ((NSText *)owner).isFieldEditor) owner = ((NSText *)owner).delegate;
    if (![owner isKindOfClass:NSView.class] || ![owner isDescendantOf:self.shelf]) return @[];

    let path = [NSMutableArray<NSNumber *> new];
    for (NSView *view = owner; view != self.shelf; view = view.superview) [path insertObject:@([view.superview.subviews indexOfObject:view]) atIndex:0];
    return path;
}

/// The same view in the new shelf, or the shelf where it looks different.
- (NSView *)viewAtPath:(NSArray<NSNumber *> *)path {
    NSView *view = self.shelf;
    for (NSNumber *place in path) {
        if (place.unsignedIntegerValue >= view.subviews.count) return self.shelf;
        view = view.subviews[place.unsignedIntegerValue];
    }
    return view.acceptsFirstResponder ? view : self.shelf;
}

// MARK: - What is asked for from outside

- (void)show:(id)sender {
    if (NSApp.isHidden) [NSApp unhideWithoutActivation];
    [self.window comeForward];
}

- (void)openSettings:(id)sender { [self.commands openSettings]; }

- (void)openAbout:(id)sender {
    [self.settings chooseAbout];
    [self.commands openSettings];
}

- (void)openPodcast:(NSString *)identifier {
    [self show:nil];
    self.awaitedPodcast = identifier;
    [self openAwaitedPodcast];
}

/// Opens it or tells that it does not exist. Only a source without a trustworthy list lets it wait.
- (void)openAwaitedPodcast {
    if (!self.awaitedPodcast) return;

    let podcast = [self.source podcastOfRegistration:self.awaitedPodcast];
    let isMissing = !podcast && self.source.supply == LWShelfSupplyReady;
    // The source knows a podcast a moment before it is in the list.
    let isListed = podcast && [[self.source.podcasts valueForKey:@"identifier"] containsObject:podcast];
    if (!isMissing && !isListed) return;

    [self stopWaiting];
    if (isMissing) [self.shelf tell:NSLocalizedString(@"Playable can't find this podcast.", @"Notice for a podcast that was asked for from outside")];
    else if (![self.shelf.state.openBook.identifier isEqualToString:podcast]) [self.shelf toggleBook:podcast];
}

/// Whoever goes on with something else is not surprised by a podcast later.
- (void)stopWaiting { self.awaitedPodcast = nil; }

@end
