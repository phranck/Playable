#import <XCTest/XCTest.h>
#import "LWAboutContent.h"
#import "LWAboutViewController.h"

/// The localized documents must ship in the same bundle as the iPhone controllers.
@interface LWAboutTests : XCTestCase
@end

@implementation LWAboutTests

/// Distinguish the localized staging name and primary icon from the product and alternative icons.
- (void)testRuntimeBuildIdentity {
    /// A dotted build and an unfamiliar icon stem catch hard-coded release values.
    NSDictionary *info = @{
        @"CFBundleDisplayName": @"Playable Test", @"CFBundleName": @"Playable",
        @"CFBundleShortVersionString": @"3.8.2", @"CFBundleVersion": @"42.1",
        @"NSHumanReadableCopyright": @"Fixture copyright",
        @"CFBundleIcons": @{
            @"CFBundlePrimaryIcon": @{@"CFBundleIconFiles": @[@"Small", @"Primary"]},
            @"CFBundleAlternateIcons": @{@"Other": @{@"CFBundleIconFiles": @[@"Alternate"]}}
        }
    };
    /// Use only in-memory metadata so the test never reads the runner's identity.
    LWAboutContent *identity = [[LWAboutContent alloc] initWithInfo:info];
    XCTAssertEqualObjects(identity.name, info[@"CFBundleDisplayName"]);
    XCTAssertEqualObjects(identity.iconName, @"Primary");
    XCTAssertEqualObjects(identity.version, @"Version 3.8.2 (42.1)");
    XCTAssertEqualObjects(identity.copyright, info[@"NSHumanReadableCopyright"]);
}

/// An absent display name or copyright must still yield the product and the Mac holder.
- (void)testIncompleteBundleMetadata {
    /// The iPhone target has no copyright entry in its source property list.
    LWAboutContent *identity = [[LWAboutContent alloc] initWithInfo:@{@"CFBundleName": @"Playable"}];
    XCTAssertEqualObjects(identity.name, @"Playable");
    XCTAssertEqualObjects(identity.version, @"");
    XCTAssertNil(identity.iconName);
    XCTAssertTrue([identity.copyright containsString:@"2017"]);
    XCTAssertTrue([identity.copyright containsString:@"Frank Gregor"]);
}

/**
 Resolves one language without changing the app or the runner's language preferences.
 @param language Language identifier of an expected bundle localization.
 @return A bundle rooted in the requested localization, or `nil` after reporting a packaging failure.
 */
- (NSBundle *)resourcesForLanguage:(NSString *)language {
    /// Use the same class bundle as both pages in a hostless run.
    NSBundle *bundle = [NSBundle bundleForClass:LWAboutContent.class];
    /// A direct localization lookup keeps a missing translation from passing through fallback.
    NSURL *directory = [bundle URLForResource:language withExtension:@"lproj"];
    XCTAssertNotNil(directory, @"Missing %@ resources", language);
    return directory ? [NSBundle bundleWithURL:directory] : nil;
}

/**
 Collects actual clickable links with their displayed text, including fragment identifiers.
 @param story Parsed document or the attributed text in the displayed text view.
 @return A mapping that exposes a lost or mismatched destination by its visible name.
 */
- (NSDictionary<NSString *, NSString *> *)destinationsInStory:(NSAttributedString *)story {
    /// Comparing labels and targets also detects link text swallowing adjacent words.
    NSMutableDictionary *targets = NSMutableDictionary.new;
    [story enumerateAttribute:NSLinkAttributeName inRange:NSMakeRange(0, story.length) options:0
                   usingBlock:^(id value, NSRange range, BOOL *stop) {
        if (value) targets[[story.string substringWithRange:range]] = [value description];
    }];
    return targets.copy;
}

/// Distinct openings detect fallback to another language in either document lookup.
- (NSDictionary<NSString *, NSString *> *)storyOpenings {
    return @{@"en": @"Podlive first took shape", @"de": @"Gedanklich entstand Podlive", @"es": @"La idea de Podlive se me ocurrió",
             @"fr": @"L’idée de Podlive remonte", @"tr": @"Podlive fikri aslında"};
}

/// Check both ends of each localized story and every linked phrase in between.
- (void)testLocalizedStoriesPreserveParagraphsAndInlineLinks {
    /// The author's original source has six paragraphs separated by blank lines.
    const NSUInteger paragraphCount = 6;
    /// The link destinations are the same in every translation.
    NSDictionary *expected = @{
        @"Radio Fritz": @"https://www.fritz.de", @"Holgi": @"https://chaos.social/@holgi#.",
        @"Tim Pritlove": @"https://mastodon.social/@timpritlove#.", @"Stefan Trauth": @"https://stefantrauth.de",
        @"Studio Link": @"https://studio-link.de", @"Heiko": @"https://www.wurst-wasser.net"
    };
    /// French puts a narrow no-break space before an exclamation mark.
    NSString *frenchSpace = @"\u202F";
    /// Use the same language set for the story and project list.
    NSDictionary *openings = self.storyOpenings;
    for (NSString *language in openings) {
        /// Read the actual resource included in this localization.
        NSBundle *resources = [self resourcesForLanguage:language];
        NSAttributedString *story = [LWAboutContent storyInBundle:resources];
        XCTAssertTrue([story.string hasPrefix:openings[language]], @"%@", language);
        /// Ignore that space so every translation has the same ending.
        NSString *text = [story.string stringByReplacingOccurrencesOfString:frenchSpace withString:@""];
        XCTAssertTrue([text hasSuffix:@"Heiko!)."], @"%@", language);
        XCTAssertEqual([story.string componentsSeparatedByString:@"\n\n"].count, paragraphCount);
        XCTAssertEqualObjects([self destinationsInStory:story], expected);
        XCTAssertFalse([story.string containsString:@"]("]);
    }
}

/// Every localization must offer the same five projects without the Mac descriptions.
- (void)testLocalizedProjectDestinations {
    /// The English document defines the order and spelling of the project names.
    NSArray<LWAboutLink *> *english = [LWAboutContent projectsInBundle:[self resourcesForLanguage:@"en"]];
    /// Each mockup row is an external link and has no library license.
    NSSet *names = [NSSet setWithArray:@[@"TUIkit", @"PlayableAirplay", @"musiccloud", @"Previously", @"Velvet"]];
    XCTAssertEqualObjects([NSSet setWithArray:[english valueForKey:@"name"]], names);
    XCTAssertEqual(english.count, names.count);
    for (NSString *language in self.storyOpenings) {
        if ([language isEqualToString:@"en"]) continue;
        /// Resolve the file inside each language directory to prevent English fallback.
        NSArray<LWAboutLink *> *projects = [LWAboutContent projectsInBundle:[self resourcesForLanguage:language]];
        XCTAssertEqualObjects([english valueForKey:@"name"], [projects valueForKey:@"name"], @"%@", language);
        XCTAssertEqualObjects([english valueForKey:@"URL"], [projects valueForKey:@"URL"], @"%@", language);
    }
    XCTAssertEqual([NSSet setWithArray:[english valueForKey:@"URL"]].count, names.count);
    for (LWAboutLink *project in english) {
        XCTAssertEqualObjects(project.URL.scheme, @"https");
        XCTAssertTrue(project.URL.host.length > 0);
        XCTAssertNil(project.license);
        XCTAssertNil(project.notice);
    }
    /// Confirm the German catalog is in the hostless target alongside the documents.
    NSBundle *resources = [self resourcesForLanguage:@"de"];
    XCTAssertEqualObjects([resources localizedStringForKey:@"Projects" value:nil table:@"About"], @"Projekte");
    XCTAssertEqualObjects([resources localizedStringForKey:@"The Story of Podlive" value:nil table:@"About"], @"Die Geschichte von Podlive");
}

/**
 Finds a displayed document or notice inside a self-sizing section without relying on child positions.
 @param root Section or descendant to inspect.
 @param type Text view for the story or label for a notice.
 @param text Exact notice text, or `nil` to find the story.
 @return The mounted matching view, or `nil` when absent.
 */
- (UIView *)findViewIn:(UIView *)root ofClass:(Class)type text:(NSString *)text {
    if ([root isKindOfClass:type] && (!text || [((UILabel *)root).text isEqualToString:text])) return root;
    for (UIView *child in root.subviews) {
        /// Descend through the section's content view and layout stack.
        UIView *match = [self findViewIn:child ofClass:type text:text];
        if (match) return match;
    }
    return nil;
}

/// Compare each displayed notice with its entire local file and check the holder and final disclaimer.
- (void)testCreditsIncludeOnlyTheLinkedLibrariesAndFullNotices {
    /// The app links the Objective-C Parse product, its Bolts dependency and the shared headers.
    NSDictionary *holders = @{@"libextobjc": @"Justin Spahr-Summers", @"Bolts": @"Facebook, Inc.", @"Parse SDK": @"Parse, LLC."};
    /// All original notices are available offline in the controller's bundle.
    NSArray<LWAboutLink *> *links = [LWAboutContent acknowledgmentsInBundle:[NSBundle bundleForClass:LWAboutContent.class]];
    XCTAssertEqualObjects([NSSet setWithArray:[links valueForKey:@"name"]], [NSSet setWithArray:holders.allKeys]);
    XCTAssertEqual(links.count, holders.count);
    /// Inspect the direct Settings destination without presenting a sheet or opening a URL.
    UITableViewController *page = [LWAboutViewController acknowledgmentsViewController];
    UIView *footer = [page tableView:page.tableView viewForFooterInSection:0];
    XCTAssertEqual([page.tableView numberOfRowsInSection:0], (NSInteger)links.count);
    for (LWAboutLink *link in links) {
        /// The MIT notice and both BSD notices have different final clauses.
        BOOL isMIT = [link.name isEqualToString:@"libextobjc"];
        XCTAssertEqualObjects(link.license, isMIT ? @"MIT" : @"BSD");
        XCTAssertEqualObjects(link.URL.host, @"github.com");
        XCTAssertTrue([link.notice containsString:holders[link.name]]);
        XCTAssertTrue([link.notice containsString:isMIT ? @"OTHER DEALINGS IN THE SOFTWARE." : @"POSSIBILITY OF SUCH DAMAGE."]);
        if ([link.name isEqualToString:@"Parse SDK"]) XCTAssertTrue([link.notice containsString:@"parse-community organization"]);
        XCTAssertNotNil([self findViewIn:footer ofClass:UILabel.class text:link.notice]);
    }
}

/// Navigate the actual rows, then check that UIKit still exposes the inline links after styling.
- (void)testAboutPushesBothListsAndRetainsSelectableStoryLinks {
    /// The detached stack exercises the shared motion policy without mounting a window.
    LWAboutViewController *about = LWAboutViewController.new;
    UINavigationController *stack = [[UINavigationController alloc] initWithRootViewController:about];
    NSBundle *bundle = [NSBundle bundleForClass:LWAboutContent.class];
    /// The two real lists must expose the same destinations as their corresponding resources.
    NSArray *lists = @[[LWAboutContent projectsInBundle:bundle], [LWAboutContent acknowledgmentsInBundle:bundle]];
    XCTAssertEqual([about.tableView numberOfRowsInSection:0], (NSInteger)lists.count);
    for (NSUInteger index = 0; index < lists.count; index++) {
        /// Exercise the delegate path used by a tap on the About page.
        NSIndexPath *path = [NSIndexPath indexPathForRow:index inSection:0];
        UITableViewCell *cell = [about tableView:about.tableView cellForRowAtIndexPath:path];
        UIListContentConfiguration *content = (UIListContentConfiguration *)cell.contentConfiguration;
        XCTAssertEqual(cell.accessoryType, UITableViewCellAccessoryDisclosureIndicator);
        XCTAssertNotNil(content.image);
        [about tableView:about.tableView didSelectRowAtIndexPath:path];
        /// Both destinations are external-link lists within the same navigation stack.
        UITableViewController *page = (UITableViewController *)stack.topViewController;
        XCTAssertEqualObjects(page.title, content.text);
        NSArray<LWAboutLink *> *links = lists[index];
        XCTAssertEqual([page.tableView numberOfRowsInSection:0], (NSInteger)links.count);
        for (NSUInteger row = 0; row < links.count; row++) {
            NSIndexPath *linkPath = [NSIndexPath indexPathForRow:row inSection:0];
            UITableViewCell *linkCell = [page tableView:page.tableView cellForRowAtIndexPath:linkPath];
            UIListContentConfiguration *label = (UIListContentConfiguration *)linkCell.contentConfiguration;
            XCTAssertEqualObjects(label.text, links[row].name);
            XCTAssertEqualObjects(label.secondaryText, links[row].license);
            XCTAssertTrue((linkCell.accessibilityTraits & UIAccessibilityTraitLink) != 0);
        }
        [stack popViewControllerAnimated:NO];
        XCTAssertEqual(stack.topViewController, about);
    }
    /// The text view leaves vertical scrolling to its enclosing table.
    UIView *footer = [about tableView:about.tableView viewForFooterInSection:0];
    UITextView *story = (UITextView *)[self findViewIn:footer ofClass:UITextView.class text:nil];
    XCTAssertTrue(story.selectable);
    XCTAssertFalse(story.editable);
    XCTAssertFalse(story.scrollEnabled);
    NSAttributedString *source = [LWAboutContent storyInBundle:bundle];
    XCTAssertEqualObjects(story.attributedText.string, source.string);
    XCTAssertEqualObjects([self destinationsInStory:story.attributedText], [self destinationsInStory:source]);
}

@end
