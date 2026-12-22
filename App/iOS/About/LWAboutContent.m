#import "LWAboutContent.h"
#import <UIKit/UIKit.h>

/// The Mac copyright starts with Podlive's first release in `AboutContent.swift`.
static const NSInteger LWFirstReleaseYear = 2017;
/// Project descriptions and story paragraphs use blank lines as block boundaries.
static NSString *const LWBlockSeparator = @"\n\n";
/// Both documents belong to the existing localized Mac resource groups.
static NSString *const LWMarkdownExtension = @"md";
/// This identifier applies to both redistribution notices from the Parse community.
static NSString *const LWBSDLicense = @"BSD";

@implementation LWAboutLink

/**
 Keeps each destination and its attribution together as rows move.
 @param name Project or library name as displayed.
 @param URL External HTTPS destination.
 @param license License identifier or `nil` for a project.
 @param notice Original text or `nil` if no notice is available.
 @return An immutable row for either list.
 */
- (instancetype)initWithName:(NSString *)name URL:(NSURL *)URL license:(NSString *)license notice:(NSString *)notice {
    self = [super init];
    if (self) {
        _name = [name copy];
        _URL = [URL copy];
        _license = [license copy];
        _notice = [notice copy];
    }
    return self;
}

@end

/**
 Reads UTF-8 resources without modifying legal text or whitespace.
 @param bundle App, tests or a specific localization.
 @param name Base resource name without a file extension.
 @param extension Resource type for bundle lookup.
 @return Original text, or `nil` when absent or unreadable.
 */
static NSString *LWAboutResource(NSBundle *bundle, NSString *name, NSString *extension) {
    /// A missing resource must not pass a null URL to the string initializer.
    NSURL *URL = [bundle URLForResource:name withExtension:extension];
    return URL ? [NSString stringWithContentsOfURL:URL encoding:NSUTF8StringEncoding error:nil] : nil;
}

/**
 Parses just the inline markup so UIKit receives the original line breaks.
 @param source Localized Markdown from a bundled document.
 @return Linked text or the source itself if Markdown parsing fails.
 */
static NSAttributedString *LWAboutMarkdown(NSString *source) {
    /// Block parsing would combine whitespace in the author's story.
    NSAttributedStringMarkdownParsingOptions *options = NSAttributedStringMarkdownParsingOptions.new;
    options.interpretedSyntax = NSAttributedStringMarkdownInterpretedSyntaxInlineOnlyPreservingWhitespace;
    return [[NSAttributedString alloc] initWithMarkdownString:source options:options baseURL:nil error:nil]
        ?: [[NSAttributedString alloc] initWithString:source];
}

@implementation LWAboutContent

- (instancetype)initWithInfo:(NSDictionary<NSString *, id> *)info {
    self = [super init];
    if (!self) return nil;
    /// Staging identifies itself through the display name even when the product name stays the same.
    NSString *displayName = info[@"CFBundleDisplayName"];
    _name = [(displayName.length ? displayName : info[(__bridge NSString *)kCFBundleNameKey] ?: @"") copy];
    /// Select only files from the primary iPhone icon, excluding alternative and tablet icons.
    NSArray<NSString *> *files = info[@"CFBundleIcons"][@"CFBundlePrimaryIcon"][@"CFBundleIconFiles"];
    _iconName = [files.lastObject copy];
    /// The class bundle also holds the catalog in the hostless test target.
    NSBundle *bundle = [NSBundle bundleForClass:LWAboutContent.class];
    /// A partial identity can occur in a test bundle without an app's build settings.
    NSString *release = info[@"CFBundleShortVersionString"];
    /// The build remains a string so dotted build numbers keep their original form.
    NSString *build = info[(__bridge NSString *)kCFBundleVersionKey];
    if (release.length && build.length) {
        _version = [NSString localizedStringWithFormat:NSLocalizedStringFromTableInBundle(@"Version %@ (%@)", @"About", bundle, @"Release and build"), release, build];
    } else {
        _version = [(release.length ? release : build ?: @"") copy];
    }
    /// The iPhone target can supply a localized notice in its own metadata.
    NSString *notice = info[@"NSHumanReadableCopyright"];
    if (notice.length) {
        _copyright = [notice copy];
    } else {
        /// Use Gregorian years even when the listener uses a different calendar.
        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        /// A device clock before the first release must not reverse the range.
        NSInteger year = [calendar component:NSCalendarUnitYear fromDate:NSDate.date];
        /// Match the Mac's single year until the second calendar year.
        NSString *years = year > LWFirstReleaseYear ? [NSString stringWithFormat:@"%ld-%ld", (long)LWFirstReleaseYear, (long)year]
                                                   : @(LWFirstReleaseYear).stringValue;
        _copyright = [NSString localizedStringWithFormat:NSLocalizedStringFromTableInBundle(
            @"Copyright © %@ Frank Gregor. All rights reserved.", @"About", bundle, @"Podlive copyright years"), years];
    }
    return self;
}

+ (NSAttributedString *)storyInBundle:(NSBundle *)bundle {
    /// Keep all internal blank lines while removing the file's trailing newline.
    NSString *story = LWAboutResource(bundle, @"AboutStory", LWMarkdownExtension);
    return LWAboutMarkdown([story stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] ?: @"");
}

+ (NSArray<LWAboutLink *> *)projectsInBundle:(NSBundle *)bundle {
    /// Both platforms share the same localized Markdown headings and destinations.
    NSString *document = LWAboutResource(bundle, @"AboutProjects", LWMarkdownExtension);
    /// Retain the source order even when a heading cannot be parsed.
    NSMutableArray<LWAboutLink *> *links = NSMutableArray.new;
    for (NSString *block in [document componentsSeparatedByString:LWBlockSeparator]) {
        /// Only a heading is actionable, even when the summary contains links.
        NSString *heading = [block componentsSeparatedByString:@"\n"].firstObject;
        if (!heading.length) continue;
        /// The heading's link supplies both the visible name and its destination.
        NSAttributedString *title = LWAboutMarkdown(heading);
        if (!title.length) continue;
        /// Foundation may store the destination as a URL or as text.
        id target = [title attribute:NSLinkAttributeName atIndex:0 effectiveRange:NULL];
        /// Only absolute HTTPS links from the bundled document can leave the app.
        NSURL *URL = [target isKindOfClass:NSString.class] ? [NSURL URLWithString:target] : target;
        if (![URL.scheme isEqualToString:@"https"] || !URL.host.length) continue;
        [links addObject:[[LWAboutLink alloc] initWithName:title.string URL:URL license:nil notice:nil]];
    }
    return links.copy;
}

+ (NSArray<LWAboutLink *> *)acknowledgmentsInBundle:(NSBundle *)bundle {
    /// These three original notices ship independently of the Mac's broader dependency list.
    NSString *extension = @"txt";
    return @[
        [[LWAboutLink alloc] initWithName:@"libextobjc" URL:[NSURL URLWithString:@"https://github.com/jspahrsummers/libextobjc"]
                                  license:@"MIT" notice:LWAboutResource(bundle, @"libextobjc-LICENSE", extension)],
        [[LWAboutLink alloc] initWithName:@"Bolts" URL:[NSURL URLWithString:@"https://github.com/parse-community/Bolts-ObjC"]
                                  license:LWBSDLicense notice:LWAboutResource(bundle, @"Bolts-LICENSE", extension)],
        [[LWAboutLink alloc] initWithName:@"Parse SDK" URL:[NSURL URLWithString:@"https://github.com/parse-community/Parse-SDK-iOS-OSX"]
                                  license:LWBSDLicense notice:LWAboutResource(bundle, @"Parse-LICENSE", extension)]
    ];
}

@end
