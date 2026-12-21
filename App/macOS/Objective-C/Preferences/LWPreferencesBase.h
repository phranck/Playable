//
//  Created by Frank Gregor on 30/06/2017.
//  Copyright © 2017 LAYERED. All rights reserved.
//

typedef NS_ENUM(NSInteger, LWPreferencesId) {
    LWPreferencesIdUndefined  = -1,
    LWPreferencesIdGeneral = 0,
    LWPreferencesIdAppearance,
    LWPreferencesIdAudio,
    LWPreferencesIdSync,
};

/**
 What every preferences pane has in common: the window background it sits on and the grid its settings
 are laid out in.

 A subclass fills `settingsGrid` in -viewDidLoad and adds nothing else, so the panes line their labels
 up against one another and the window can take its size from whichever one is showing.
 */
@interface LWPreferencesBase : NSViewController

@property (nonatomic, assign) LWPreferencesId preferencesId;
@property (nonatomic, readonly) NSString *_Nullable preferencesIdentifier;

/**
 The grid the pane lays its settings out in.

 It has two columns: labels on the left, ending flush against the middle, and controls on the right,
 starting there. Each setting is one row, added with -addRowWithViews:.
 */
@property (nonatomic, readonly) NSGridView *_Nonnull settingsGrid;

/**
 A label for the grid's left column, saying what the control beside it changes.

 @param labelText The wording, already localized.
 @return The label, ready to go into a grid row.
 */
+ (NSTextField *_Nonnull)settingsLabelWithString:(NSString *_Nonnull)labelText;

/**
 A quieter, wrapping label for the grid's right column, explaining what the control above it does.

 It wraps at a fixed width, because the window takes its own width from this pane and would otherwise
 grow as wide as the longest sentence.

 @param descriptionText The wording, already localized.
 @return The label, ready to go into a grid row.
 */
+ (NSTextField *_Nonnull)settingsDescriptionWithString:(NSString *_Nonnull)descriptionText;


@end

/// The gap between two controls standing beside one another, which is the same gap the grid leaves
/// between its label column and its controls.
FOUNDATION_EXPORT const CGFloat kLWSettingsControlSpacing;
