//
//  LWInputField.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import "LWInputField.h"
#import "Macros.h"
#import "NSColor+Shelf.h"
#import "NSView+WindowDrag.h"

const CGFloat LWInputFieldHeight = 44;

static const CGFloat kRadius = 12, kPadding = 14, kGround = 0.06, kFrame = 2, kPale = 0.4;
static void *kResponderContext = &kResponderContext;

@interface LWInputField () <NSTextFieldDelegate>
@end

@implementation LWInputField {
    NSTextField *_field;
    BOOL _isWrittenIn;
}

- (instancetype)initWithName:(NSString *)name kind:(LWInputKind)kind {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, 0, LWInputFieldHeight)])) return nil;

    _kind = kind;
    _enabled = YES;
    let isSecret = kind == LWInputKindPassword || kind == LWInputKindNewPassword;
    _field = isSecret ? NSSecureTextField.new : NSTextField.new;
    _field.font = [NSFont systemFontOfSize:15];
    _field.textColor = NSColor.shelfTextColor;
    _field.placeholderAttributedString = [[NSAttributedString alloc] initWithString:name attributes:@{
        NSFontAttributeName: _field.font, NSForegroundColorAttributeName: NSColor.shelfSecondaryTextColor
    }];
    _field.cell.accessibilityLabel = name;
    _field.bordered = NO;
    _field.drawsBackground = NO;
    _field.focusRingType = NSFocusRingTypeNone;
    _field.cell.usesSingleLineMode = YES;
    _field.cell.scrollable = YES;
    _field.contentType = @[NSTextContentTypeUsername, NSTextContentTypeEmailAddress, NSTextContentTypePassword, NSTextContentTypeNewPassword][kind];
    _field.delegate = self;
    [self addSubview:_field];
    return self;
}

- (void)dealloc { [self.window removeObserver:self forKeyPath:@"firstResponder" context:kResponderContext]; }

- (BOOL)isFlipped { return YES; }

- (NSString *)text { return _field.stringValue; }
- (void)setText:(NSString *)text { _field.stringValue = text; }

- (void)setEnabled:(BOOL)enabled {
    _enabled = enabled;
    _field.enabled = enabled;
    self.alphaValue = enabled ? 1 : kPale;
}

- (void)focus {
    [self.window makeFirstResponder:_field];
}

- (void)mouseDown:(NSEvent *)event { if (self.isEnabled) [self focus]; }
- (BOOL)keepsDragOfPress:(NSEvent *)press { return self.isEnabled; }

- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.IBeamCursor]; }

- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size];
    let height = _field.intrinsicContentSize.height;
    // The field keeps 2 points beside its text.
    _field.frame = [self backingAlignedRect:NSMakeRect(kPadding - 2, (size.height - height) / 2, MAX(0, size.width - 2 * kPadding + 4), height)
                                    options:NSAlignAllEdgesNearest];
    self.needsDisplay = YES;
}

- (void)drawRect:(NSRect)dirtyRect {
    [[NSColor.shelfTextColor colorWithAlphaComponent:kGround] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:kRadius yRadius:kRadius] fill];
    if (!_isWrittenIn) return;

    let frame = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, kFrame / 2, kFrame / 2) xRadius:kRadius - kFrame / 2 yRadius:kRadius - kFrame / 2];
    frame.lineWidth = kFrame;
    [NSColor.shelfFocusColor setStroke];
    [frame stroke];
}

// MARK: - Keyboard

/// The window tells who is written in, which is the shared editor and never the field itself.
- (void)viewWillMoveToWindow:(NSWindow *)window {
    [super viewWillMoveToWindow:window];
    [self.window removeObserver:self forKeyPath:@"firstResponder" context:kResponderContext];
    [window addObserver:self forKeyPath:@"firstResponder" options:0 context:kResponderContext];
}

- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if (context != kResponderContext) {
        [super observeValueForKeyPath:path ofObject:object change:change context:context];
        return;
    }
    let owner = self.window.firstResponder;
    let isWrittenIn = owner == _field || (_field.currentEditor && owner == _field.currentEditor);
    if (isWrittenIn == _isWrittenIn) return;

    _isWrittenIn = isWrittenIn;
    self.needsDisplay = YES;
    if (isWrittenIn) [self scrollRectToVisible:NSInsetRect(self.bounds, 0, -LWInputFieldHeight)];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)command {
    if (command == @selector(insertNewline:)) {
        if (self.submit) self.submit();
        return YES;
    }
    // Escape closes the page here like everywhere else in the shelf.
    if (command == @selector(cancelOperation:) && NSApp.currentEvent.type == NSEventTypeKeyDown) {
        [self.nextResponder keyDown:NSApp.currentEvent];
        return YES;
    }
    return NO;
}

@end
