#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// A project or library with an external destination. Only libraries have a local notice.
@interface LWAboutLink : NSObject
/// Display name from the project heading or the library's credit.
@property (nonatomic, copy, readonly) NSString *name;
/// Public HTTPS address opened by the corresponding row.
@property (nonatomic, copy, readonly) NSURL *URL;
/// Short license identifier beside a library, absent for other projects.
@property (nonatomic, copy, readonly, nullable) NSString *license;
/// Complete original license text, absent on project rows or if packaging failed.
@property (nonatomic, copy, readonly, nullable) NSString *notice;
@end

/// Reads the installed build identity separately from the localized resources shared with the hostless tests.
@interface LWAboutContent : NSObject
/// The localized display name, falling back to the product name.
@property (nonatomic, copy, readonly) NSString *name;
/// Marketing version and build, empty when the bundle has neither.
@property (nonatomic, copy, readonly) NSString *version;
/// A supplied bundle notice takes precedence over the Mac copyright format.
@property (nonatomic, copy, readonly) NSString *copyright;
/// The final primary icon file stem, absent in bundles without a primary icon.
@property (nonatomic, copy, readonly, nullable) NSString *iconName;
/**
 Resolves the build identity without consulting a shared application object.
 @param info The installed bundle's metadata, including any localized overrides.
 @return Presentation strings and the primary icon resource name for this build.
 */
- (instancetype)initWithInfo:(NSDictionary<NSString *, id> *)info;
/**
 Reads the complete localized Mac story with its original paragraph breaks and links.
 @param bundle Resource bundle or a single localization within it.
 @return Inline Markdown content, empty if the resource is missing.
 */
+ (NSAttributedString *)storyInBundle:(NSBundle *)bundle;
/**
 Reads the linked heading of each project without displaying the Mac descriptions.
 @param bundle Resource bundle or a single localization within it.
 @return Project destinations in document order, omitting malformed headings.
 */
+ (NSArray<LWAboutLink *> *)projectsInBundle:(NSBundle *)bundle;
/**
 Associates the linked iPhone libraries with their redistribution notices.
 @param bundle Bundle containing the three original license files.
 @return One external link and local notice per library, including the Bolts dependency of Parse.
 */
+ (NSArray<LWAboutLink *> *)acknowledgmentsInBundle:(NSBundle *)bundle;
@end

NS_ASSUME_NONNULL_END
