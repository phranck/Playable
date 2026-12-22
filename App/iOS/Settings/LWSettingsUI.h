#import "LWSettingsPreferences.h"
#import "LWCatalogViewController.h"

/// The hostless tests package the same catalog in their own bundle.
#define LWSettingsText(key, comment) NSLocalizedStringFromTableInBundle(key, @"Settings", [NSBundle bundleForClass:LWSettingsPreferences.class], comment)

/// Single-line rows share the height of the language list and analyzer control.
static const CGFloat LWSettingsRowHeight = 54;

/**
 Creates a self-sizing value cell. Larger text and long names may wrap.
 @param title The primary label.
 @param value Optional account or language detail.
 @param symbol Optional SF Symbol name.
 @return An inset list row with a minimum height and no preset accessory.
 */
static inline UITableViewCell *LWSettingsCell(NSString *title, NSString *value, NSString *symbol) {
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    UIListContentConfiguration *content = UIListContentConfiguration.valueCellConfiguration;
    content.text = title;
    content.secondaryText = value;
    content.textProperties.numberOfLines = 0;
    content.secondaryTextProperties.numberOfLines = 0;
    if (symbol) {
        UIImageSymbolConfiguration *palette = [UIImageSymbolConfiguration configurationWithHierarchicalColor:UIColor.labelColor];
        content.image = [UIImage systemImageNamed:symbol withConfiguration:palette];
    }
    cell.contentConfiguration = content;
    cell.tintColor = UIColor.labelColor;
    [cell.contentView.heightAnchor constraintGreaterThanOrEqualToConstant:LWSettingsRowHeight].active = YES;
    return cell;
}
