//
//  LWTransferRow.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWTransferRow.h"
#import "LWFeed.h"
#import "LWPillButton.h"
#import "LWSettingsFlow.h"
#import "LWSettingsText.h"
#import "LWShelfWindow.h"
#import "Macros.h"
#import "NSColor+Shelf.h"

/// How far an import is appears only where it takes longer than this, in seconds.
static const NSTimeInterval kPatience = 0.4;
/// How many podcasts are named that could not be followed.
static const NSUInteger kMostNames = 3;

/// A sentence with a number in it, which decides about its form.
static NSString *Counted(NSString *key, NSUInteger count) { return [NSString localizedStringWithFormat:LWSettingsText(key), (long)count]; }

@implementation LWTransferRow {
    LWSubscriptionTransfer *_transfer;
    LWSettingsSystem *_system;
    LWPillButton *_import, *_export, *_cancel;
    NSTextField *_message;
    BOOL _isPatient, _wasImporting;
}

- (instancetype)initWithTransfer:(LWSubscriptionTransfer *)transfer system:(LWSettingsSystem *)system {
    let import = [[LWPillButton alloc] initWithTitle:LWSettingsText(@"Import") height:LWPillHeight];
    let export = [[LWPillButton alloc] initWithTitle:LWSettingsText(@"Export") height:LWPillHeight];
    let cancel = [[LWPillButton alloc] initWithTitle:LWSettingsText(@"Cancel") height:LWPillHeight];
    import.accessibilityLabel = LWSettingsText(@"Import subscriptions");
    export.accessibilityLabel = LWSettingsText(@"Export subscriptions");
    cancel.accessibilityLabel = LWSettingsText(@"Cancel the import");
    let message = LWSettingsLabel(@"", 13.5, NSFontWeightMedium, NSColor.shelfTextColor);
    let flow = [[LWSettingsFlow alloc] initWithItems:@[import, export, cancel, message]];
    if (!(self = [super initWithTitle:LWSettingsText(@"Take your subscriptions along")
                                 note:LWSettingsText(@"As an OPML file that every podcast app understands.") accessory:nil control:flow])) return nil;

    _transfer = transfer;
    _system = system;
    _import = import;
    _export = export;
    _cancel = cancel;
    _message = message;
    _wasImporting = transfer.isImporting;
    for (LWPillButton *button in @[import, export, cancel]) button.weight = NSFontWeightRegular;
    @weakify(self);
    import.action = ^{ @strongify(self); [self chooseFile]; };
    export.action = ^{ @strongify(self); [self export]; };
    cancel.action = ^{ [transfer cancel]; };
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(transferDidChange) name:LWSubscriptionTransferDidChangeNotification object:transfer];
    [self show];
    return self;
}

- (void)chooseFile {
    if (_transfer.isImporting) return;

    let transfer = _transfer;
    [_system chooseSubscriptionsIn:self.window completion:^(NSURL *file) { if (file) [transfer importFile:file]; }];
}

- (void)export {
    // A file without some of them would look like a complete one.
    if (!_transfer.isReady) return [self tell:LWSettingsText(@"Playable is still loading your subscriptions. Try again in a moment.")];

    let data = _transfer.exportedFile;
    if (!data) return [self tell:LWSettingsText(@"You have not subscribed to anything yet.")];

    @weakify(self);
    [_system saveSubscriptions:data in:self.window completion:^(NSError *error) {
        @strongify(self);
        if (error) [self tell:LWSettingsText(@"The file could not be saved. Try another place.")];
    }];
}

// MARK: - What it shows

- (void)transferDidChange {
    let isImporting = _transfer.isImporting;
    if (isImporting && !_wasImporting) {
        _isPatient = YES;
        @weakify(self);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kPatience * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @strongify(self);
            if (!self) return;
            self->_isPatient = NO;
            [self show];
        });
    }
    let hasEnded = !isImporting && _wasImporting;
    _wasImporting = isImporting;
    [self show];
    if (hasEnded && self.window) LWShelfAnnounce(_message.stringValue, self);
}

- (void)show {
    let isImporting = _transfer.isImporting;
    // The keyboard stays on the button that takes the place of the pressed one.
    let focus = self.window.firstResponder;
    let hadFocus = focus == _import || focus == _export || focus == _cancel;
    _import.hidden = _export.hidden = isImporting;
    _cancel.hidden = !isImporting;
    if (hadFocus && ((NSView *)focus).isHidden) [self.window makeFirstResponder:isImporting ? _cancel : _import];

    if (!isImporting) [self write:_transfer.result ? [self sentenceFor:_transfer.result] : @""];
    else if (_isPatient) [self write:@""];
    else if (!_transfer.total) [self write:LWSettingsText(@"Playable is reading the file.")];
    else [self write:[NSString localizedStringWithFormat:LWSettingsText(@"%1$ld of %2$ld podcasts"), (long)_transfer.done, (long)_transfer.total]];
}

- (void)tell:(NSString *)sentence {
    [self write:sentence];
    LWShelfAnnounce(sentence, self);
}

- (void)write:(NSString *)sentence {
    _message.stringValue = sentence;
    _message.hidden = !sentence.length;
    if (self.didResize) self.didResize();
}

- (NSString *)sentenceFor:(LWTransferResult *)result {
    if (result.error) {
        if (![result.error.domain isEqualToString:LWFeedErrorDomain]) return LWSettingsText(@"Playable cannot open this file.");
        return result.error.code == LWFeedErrorTooLarge ? LWSettingsText(@"This file is too large.") : LWSettingsText(@"There are no podcasts in this file.");
    }

    let sentences = [NSMutableArray<NSString *> new];
    if (result.isCancelled) [sentences addObject:LWSettingsText(@"The import was canceled.")];
    if (result.added) [sentences addObject:Counted(@"%ld podcasts are new.", result.added)];
    if (result.known) [sentences addObject:Counted(@"You already had %ld.", result.known)];
    let count = result.refused.count;
    if (count) {
        var names = [[result.refused subarrayWithRange:NSMakeRange(0, MIN(count, kMostNames))] componentsJoinedByString:@", "];
        if (count > kMostNames) names = [names stringByAppendingString:@" …"];
        [sentences addObject:[NSString stringWithFormat:@"%@ %@", Counted(@"%ld could not be read:", count), names]];
    }
    return [sentences componentsJoinedByString:@" "];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    // Once the row goes away its sentence has been read.
    if (!self.window && !_transfer.isImporting) [_transfer forgetResult];
}

@end
