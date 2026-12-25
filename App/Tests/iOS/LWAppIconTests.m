#import <XCTest/XCTest.h>
#import "LWAppearanceViewController.h"
#import "LWAppIcon.h"
#import "LWAppLanguage.h"
#import "LWSettingsPreferences.h"

/// Stands in for iOS. The hostless tests have no application whose icon could change.
@interface LWAppIconTestHost : NSObject <LWAppIconHost>
/// The answer to the open request, held back until a test delivers it.
@property (nonatomic, copy) void (^answer)(NSError *);
/// Counts requests so a second tap during the first cannot go unnoticed.
@property (nonatomic) NSUInteger requests;
/// Changes only when iOS accepts the request.
@property (nonatomic, copy) NSString *alternateIconName;
/// The last requested name, `nil` for the primary icon.
@property (nonatomic, copy) NSString *requested;
@end

@implementation LWAppIconTestHost
- (void)setAlternateIconName:(NSString *)name completionHandler:(void (^)(NSError *))completion {
    self.requests++;
    self.requested = name;
    self.answer = completion;
}

/**
 Answers the open request as iOS does.
 @param error The reason for a refusal, or `nil` to accept the icon.
 */
- (void)finish:(NSError *)error {
    if (!error) self.alternateIconName = self.requested;
    self.answer(error);
}
@end

/// Records the message because a page without a window cannot present it.
@interface LWAppIconTestPage : LWAppearanceViewController
/// The message about a refused icon.
@property (nonatomic, strong) UIAlertController *message;
@end

@implementation LWAppIconTestPage
- (void)presentViewController:(UIViewController *)controller animated:(BOOL)animated completion:(void (^)(void))completion {
    self.message = (UIAlertController *)controller;
}
@end

/// Choosing the app icon on the Appearance page, with a stand-in for iOS.
@interface LWAppIconTests : XCTestCase
/// Starts with the primary icon.
@property (nonatomic, strong) LWAppIconTestHost *host;
/// The page under test.
@property (nonatomic, strong) LWAppIconTestPage *page;
@end

@implementation LWAppIconTests

- (void)setUp {
    [super setUp];
    self.host = LWAppIconTestHost.new;
    [self openPage];
}

/// Opens the page again, as after leaving Settings.
- (void)openPage {
    NSString *suite = [NSString stringWithFormat:@"%@.%@", NSStringFromClass(self.class), NSUUID.UUID.UUIDString];
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suite];
    [self addTeardownBlock:^{ [defaults removePersistentDomainForName:suite]; }];
    self.page = [[LWAppIconTestPage alloc] initWithPreferences:[[LWSettingsPreferences alloc] initWithDefaults:defaults] iconHost:self.host];
    [self.page loadViewIfNeeded];
}

/**
 Collects the icon tiles in reading order.
 @param view Root of the page or one of its containers.
 @return Tiles in the order VoiceOver visits them.
 */
- (NSArray<UIControl *> *)tilesIn:(UIView *)view {
    if ([view isKindOfClass:UIControl.class]) {
        NSArray *actions = [(UIControl *)view actionsForTarget:self.page forControlEvent:UIControlEventTouchUpInside];
        return [actions containsObject:@"selectIcon:"] ? @[(UIControl *)view] : @[];
    }
    NSMutableArray *tiles = NSMutableArray.new;
    for (UIView *child in view.subviews) [tiles addObjectsFromArray:[self tilesIn:child]];
    return tiles;
}

/// The names of all tiles that are marked as selected, for the eye and for VoiceOver.
- (NSArray<NSString *> *)selection {
    NSMutableArray *names = NSMutableArray.new;
    for (UIControl *tile in [self tilesIn:self.page.view]) {
        BOOL spoken = (tile.accessibilityTraits & UIAccessibilityTraitSelected) != 0;
        XCTAssertEqual(tile.selected, spoken);
        if (tile.selected) [names addObject:tile.accessibilityLabel];
    }
    return names;
}

/**
 Taps a tile. A hostless test has no application that could dispatch the action.
 @param index Position in reading order.
 */
- (void)tap:(NSUInteger)index {
    IMP action = [self.page methodForSelector:NSSelectorFromString(@"selectIcon:")];
    ((void (*)(id, SEL, id))action)(self.page, NSSelectorFromString(@"selectIcon:"), [self tilesIn:self.page.view][index]);
}

/// Lets the page handle an answer that it moves to the main queue.
- (void)settle {
    XCTestExpectation *settled = [self expectationWithDescription:@"Main queue"];
    dispatch_async(dispatch_get_main_queue(), ^{ [settled fulfill]; });
    [self waitForExpectations:@[settled] timeout:1];
}

/// The order and the names passed to iOS are fixed. The names must match the compiled icons.
- (void)testIconsInTheirOrder {
    NSArray *names = [LWAppIcon.all valueForKey:@"alternateName"];
    NSArray *expected = @[NSNull.null, @"Ember", @"Bordeaux", @"Paper", @"Candy", @"NeonNight", @"Pool", @"Flamingo"];
    XCTAssertEqualObjects(names, expected);
    NSArray *titles = @[@"Live Light", @"Ember", @"Bordeaux", @"Paper", @"Candy", @"Neon Night", @"Pool", @"Flamingo"];
    XCTAssertEqualObjects([[self tilesIn:self.page.view] valueForKey:@"accessibilityLabel"], titles);
}

/// Each iOS shows its own look. Later versions keep the newest one, and larger iPhones show larger icons.
- (void)testLookFollowsTheSystemAndTheScreen {
    const struct { NSInteger version; CGSize screen; CGFloat scale; NSInteger design; CGFloat side; } cases[] = {
        {18, {375, 667}, 2, 18, 60}, {18, {414, 896}, 2, 18, 64}, {18, {393, 852}, 3, 18, 60}, {18, {430, 932}, 3, 18, 64},
        {26, {375, 667}, 2, 26, 60}, {26, {414, 896}, 2, 26, 64}, {26, {393, 852}, 3, 26, 64}, {26, {440, 956}, 3, 26, 68},
        {27, {390, 844}, 3, 27, 64}, {31, {440, 956}, 3, 27, 68}
    };
    for (NSUInteger index = 0; index < sizeof(cases) / sizeof(*cases); index++) {
        LWAppIconLook look = LWAppIconLookMake(cases[index].version, cases[index].screen, cases[index].scale);
        XCTAssertEqual(look.design, cases[index].design, @"%lu", index);
        XCTAssertEqual(look.side, cases[index].side, @"%lu", index);
        /// iOS 26 made the icons rounder.
        XCTAssertEqualWithAccuracy(look.cornerRadius / look.side, look.design == 18 ? 0.2245 : 0.26, 0.0001, @"%lu", index);
    }
}

/// Every icon has its own picture in each look, at exactly the size of the Home Screen.
- (void)testEveryIconHasItsOwnPictures {
    NSMutableSet *pictures = NSMutableSet.new;
    for (NSNumber *version in @[@18, @26, @27]) {
        LWAppIconLook look = LWAppIconLookMake(version.integerValue, CGSizeMake(390, 844), 3);
        for (LWAppIcon *icon in LWAppIcon.all) {
            UIImage *image = [icon imageForLook:look];
            XCTAssertNotNil(image, @"%@ %@", icon.title, version);
            XCTAssertEqual(CGImageGetWidth(image.CGImage), (size_t)(3 * look.side), @"%@ %@", icon.title, version);
            if (image) [pictures addObject:UIImagePNGRepresentation(image)];
        }
    }
    XCTAssertEqual(pictures.count, 3 * LWAppIcon.all.count);
}

/**
 Collects the pictures of all tiles.
 @return Image views in reading order.
 */
- (NSArray<UIImageView *> *)tilePictures {
    NSMutableArray *pictures = NSMutableArray.new;
    for (UIControl *tile in [self tilesIn:self.page.view]) {
        for (UIView *view in tile.subviews) if ([view isKindOfClass:UIImageView.class]) [pictures addObject:view];
    }
    return pictures;
}

/**
 Draws a view as it appears in its window.
 @param view A view with a finished layout.
 @return PNG data for an exact comparison.
 */
- (NSData *)drawingOf:(UIView *)view {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:view.bounds.size];
    return [renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *context) { [view.layer renderInContext:context.CGContext]; }];
}

/// An app cannot read the icon style of the Home Screen. The light icon stays, whatever the device and the theme show.
- (void)testPicturesStayLight {
    /// The window takes the part of the device, the page that of the theme chosen in Playable.
    UIWindow *device = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 390, 844)];
    NSArray<NSData *> *light;
    for (NSNumber *deviceStyle in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark)]) {
        for (NSNumber *theme in @[@(UIUserInterfaceStyleLight), @(UIUserInterfaceStyleDark)]) {
            [self openPage];
            device.overrideUserInterfaceStyle = deviceStyle.integerValue;
            self.page.overrideUserInterfaceStyle = theme.integerValue;
            device.rootViewController = self.page;
            [device addSubview:self.page.view];
            self.page.view.frame = device.bounds;
            [device layoutIfNeeded];
            NSMutableArray<NSData *> *drawings = NSMutableArray.new;
            for (UIImageView *picture in [self tilePictures]) {
                XCTAssertEqual(picture.traitCollection.userInterfaceStyle, theme.integerValue);
                [drawings addObject:[self drawingOf:picture]];
            }
            /// About and the account sheet use this picture.
            UIImageView *large = [[UIImageView alloc] initWithImage:LWAppIcon.current.image];
            [self.page.view addSubview:large];
            [drawings addObject:[self drawingOf:large]];
            XCTAssertEqual(drawings.count, LWAppIcon.all.count + 1);
            light = light ?: drawings;
            XCTAssertEqualObjects(drawings, light, @"Device %@, theme %@", deviceStyle, theme);
        }
    }
}

/// A picture between two pixels would look softer than on the Home Screen.
- (void)testPicturesCoverWholePixels {
    for (NSNumber *version in @[@18, @26, @27]) {
        for (NSNumber *width in @[@375, @390, @393, @402, @414, @430, @440]) {
            [self openPage];
            self.page.iconLook = LWAppIconLookMake(version.integerValue, CGSizeMake(width.doubleValue, 900), 3);
            [self.page loadView];
            XCTAssertEqual([self columnsAtWidth:width.doubleValue size:UIContentSizeCategoryLarge], 4U, @"%@ %@", version, width);
            for (UIImageView *picture in [self tilePictures]) {
                CGFloat scale = picture.traitCollection.displayScale;
                CGRect frame = [picture convertRect:picture.bounds toView:self.page.view];
                XCTAssertEqualWithAccuracy(CGRectGetWidth(frame), self.page.iconLook.side, 0.001);
                XCTAssertEqualWithAccuracy(CGRectGetHeight(frame), self.page.iconLook.side, 0.001);
                XCTAssertEqualWithAccuracy(CGRectGetMinX(frame) * scale, round(CGRectGetMinX(frame) * scale), 0.001, @"%@ %@", version, width);
                XCTAssertEqualWithAccuracy(CGRectGetMinY(frame) * scale, round(CGRectGetMinY(frame) * scale), 0.001, @"%@ %@", version, width);
            }
        }
    }
}

/// Without a choice, and with a name this version does not know, the app shows Live Light.
- (void)testPrimaryIconWithoutAKnownName {
    XCTAssertEqualObjects([self selection], @[@"Live Light"]);
    self.host.alternateIconName = @"Retired";
    [self openPage];
    XCTAssertEqualObjects([self selection], @[@"Live Light"]);
    XCTAssertEqualObjects([LWAppIcon iconNamed:nil], LWAppIcon.all.firstObject);
    XCTAssertEqualObjects([LWAppIcon iconNamed:@"Retired"], LWAppIcon.all.firstObject);
    XCTAssertEqualObjects([LWAppIcon iconNamed:@"Pool"].title, @"Pool");
}

/// Every icon can be chosen, survives leaving the page, and leads back to the primary icon.
- (void)testChoosingEachIcon {
    for (NSUInteger step = 1; step <= LWAppIcon.all.count; step++) {
        LWAppIcon *icon = LWAppIcon.all[step % LWAppIcon.all.count];
        [self tap:step % LWAppIcon.all.count];
        XCTAssertEqual(self.host.requests, step);
        XCTAssertEqualObjects(self.host.requested, icon.alternateName);
        XCTAssertEqualObjects([self selection], @[icon.title]);
        [self.host finish:nil];
        [self settle];
        XCTAssertEqualObjects([self selection], @[icon.title]);
        [self openPage];
        XCTAssertEqualObjects([self selection], @[icon.title]);
    }
    XCTAssertNil(self.page.message);
}

/// The current icon and a tap during an open request ask iOS for nothing.
- (void)testNeedlessTapsAskForNothing {
    [self tap:0];
    XCTAssertEqual(self.host.requests, 0U);
    [self tap:1];
    [self tap:2];
    XCTAssertEqual(self.host.requests, 1U);
    XCTAssertEqualObjects([self selection], @[@"Ember"]);
}

/// A refusal returns to the icon that iOS still shows and names the reason. The next attempt works.
- (void)testRefusalReturnsToTheRealIcon {
    self.host.alternateIconName = @"Paper";
    [self openPage];
    [self tap:5];
    XCTAssertEqualObjects([self selection], @[@"Neon Night"]);
    NSError *reason = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:@{NSLocalizedDescriptionKey: @"Not now."}];
    [self.host finish:reason];
    [self settle];
    XCTAssertEqualObjects([self selection], @[@"Paper"]);
    XCTAssertEqualObjects(self.page.message.message, @"Not now.");
    XCTAssertTrue(self.page.message.title.length > 0);
    XCTAssertEqual(self.page.message.actions.count, 1U);
    [self tap:5];
    [self.host finish:nil];
    [self settle];
    XCTAssertEqualObjects([self selection], @[@"Neon Night"]);
}

/**
 Lays the page out for one phone width and text size.
 @param width Page width in points.
 @param size Preferred text size.
 @return Number of tiles in the first row.
 */
- (NSUInteger)columnsAtWidth:(CGFloat)width size:(UIContentSizeCategory)size {
    self.page.traitOverrides.preferredContentSizeCategory = size;
    self.page.view.frame = CGRectMake(0, 0, width, 900);
    [self.page.view setNeedsLayout];
    [self.page.view layoutIfNeeded];
    [self.page.view layoutIfNeeded];
    NSArray<UIControl *> *tiles = [self tilesIn:self.page.view];
    XCTAssertEqual(tiles.count, LWAppIcon.all.count);
    NSUInteger columns = 0;
    CGFloat top = CGRectGetMinY([tiles.firstObject convertRect:tiles.firstObject.bounds toView:self.page.view]);
    for (UIControl *tile in tiles) {
        CGRect frame = [tile convertRect:tile.bounds toView:self.page.view];
        XCTAssertTrue(CGRectGetMinX(frame) >= 0 && CGRectGetMaxX(frame) <= width, @"%@", tile.accessibilityLabel);
        if (CGRectGetMinY(frame) == top) columns++;
        /// Compare each word with the caption's width. A label cuts a longer word in two.
        UILabel *caption = tile.subviews.firstObject;
        for (NSString *word in [caption.text componentsSeparatedByString:@" "]) {
            CGFloat needed = [word sizeWithAttributes:@{NSFontAttributeName: caption.font}].width;
            XCTAssertLessThanOrEqual(needed, CGRectGetWidth(caption.bounds), @"%@ %@ %g", word, size, width);
        }
    }
    return columns;
}

/// In every language, four columns fit each phone at the default size. Larger text uses fewer and cuts no name.
- (void)testColumnsFollowTextSize {
    NSBundle *bundle = [NSBundle bundleForClass:LWAppIcon.class];
    NSString *original = bundle.preferredLocalizations.firstObject;
    [self addTeardownBlock:^{ [LWAppLanguage useLanguages:@[original] inBundle:bundle]; }];
    for (NSString *language in @[@"en", @"de", @"es", @"fr", @"tr"]) {
        [LWAppLanguage useLanguages:@[language] inBundle:bundle];
        [self openPage];
        for (NSNumber *width in @[@375, @390, @414, @440]) {
            XCTAssertEqual([self columnsAtWidth:width.doubleValue size:UIContentSizeCategoryLarge], 4U, @"%@ %@", language, width);
            NSUInteger large = [self columnsAtWidth:width.doubleValue size:UIContentSizeCategoryAccessibilityMedium];
            NSUInteger largest = [self columnsAtWidth:width.doubleValue size:UIContentSizeCategoryAccessibilityExtraExtraExtraLarge];
            XCTAssertLessThan(large, 4U, @"%@ %@", language, width);
            XCTAssertLessThanOrEqual(largest, large, @"%@ %@", language, width);
            /// The way back must restore the two rows of four.
            XCTAssertEqual([self columnsAtWidth:width.doubleValue size:UIContentSizeCategoryLarge], 4U, @"%@ %@", language, width);
        }
    }
}

@end
