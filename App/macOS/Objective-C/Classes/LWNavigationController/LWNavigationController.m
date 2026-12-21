//
//  Created by Frank Gregor on 10.01.15.
//  Copyright (c) 2015 LAYERED. All rights reserved.
//
//  Initial idea has been adapted from BFNavigationController, but with some improvements.
//  @see: https://github.com/bfolder/BFNavigationController/blob/master/BFNavigationController/BFNavigationController.m

/*
 The MIT License (MIT)
 Copyright © 2016 Frank Gregor, <phranck@cocoanaut.com>
 http://cocoanaut.mit-license.org

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the “Software”), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED “AS IS”, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.
 */

#import <objc/runtime.h>
#import "LWNavigationController.h"

NSString *const LWNavigationControllerWillShowViewControllerNotification = @"LWNavigationControllerWillShowViewControllerNotification";
NSString *const LWNavigationControllerDidShowViewControllerNotification = @"LWNavigationControllerDidShowViewControllerNotification";
NSString *const LWNavigationControllerWillPopViewControllerNotification = @"LWNavigationControllerWillPopViewControllerNotification";
NSString *const LWNavigationControllerDidPopViewControllerNotification = @"LWNavigationControllerDidPopViewControllerNotification";

NSString *const LWNavigationControllerNotificationUserInfoKey = @"viewController";


@interface LWNavigationController () {
    NSMutableArray *_viewControllers;
}
@end

@implementation LWNavigationController

#pragma mark - Creating Navigation Controllers

- (instancetype)initWithRootViewController:(__kindof NSViewController *)viewController {
    self = [super initWithNibName:nil bundle:nil];
    if (!self) return nil;

    _delegate = nil;
    _viewControllers = [NSMutableArray array];

    if (!viewController) {
        viewController = [[NSViewController alloc] init];
        viewController.view = [[NSView alloc] initWithFrame:NSZeroRect];
    }

    NSRect viewControllerFrame = viewController.view.bounds;

    [_viewControllers addObject:viewController];

    self.view = [[NSView alloc] initWithFrame:viewControllerFrame];
    self.view.translatesAutoresizingMaskIntoConstraints = YES;
    self.view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.view.wantsLayer = YES;

    // setup configuration
    self.configuration = [LWNavigationControllerConfiguration defaultConfiguration];
    self.backgroundColor = [NSColor clearColor];

    // inject navigation controller
    if ([viewController respondsToSelector:@selector(setNavigationController:)]) {
        [viewController performSelector:@selector(setNavigationController:) withObject:self];
    }

    [self.view addSubview:viewController.view];
    viewController.view.translatesAutoresizingMaskIntoConstraints = self.view.translatesAutoresizingMaskIntoConstraints;
    viewController.view.autoresizingMask = self.view.autoresizingMask;
    viewController.view.wantsLayer = self.view.wantsLayer;

    // Initial controller will appear on startup
    if ([viewController respondsToSelector:@selector(viewWillAppear:)]) {
        [(id<LWViewController>)viewController viewWillAppear:NO];
    }

    return self;
}

#pragma mark - Pushing and Popping Stack Items

- (void)setViewControllers:(NSArray<__kindof NSViewController *> *)viewControllers {
    [self setViewControllers:viewControllers animated:NO];
}

- (void)setViewControllers:(NSArray<__kindof NSViewController *> *)viewControllers animated:(BOOL)animated {
    NSViewController *currentVisibleController = self.visibleViewController;
    NSViewController *newVisibleController = [viewControllers lastObject];

    BOOL push = !([_viewControllers containsObject:newVisibleController] && [_viewControllers indexOfObject:newVisibleController] < [_viewControllers count] - 1);
    _viewControllers = [viewControllers mutableCopy];

    for (NSViewController *viewController in _viewControllers) {
        if ([viewController respondsToSelector:@selector(setNavigationController:)]) {
            [viewController performSelector:@selector(setNavigationController:) withObject:self];
        }
    }

    [self _transitionFromViewController:currentVisibleController toViewController:newVisibleController animated:animated push:push];
}

- (void)pushViewController:(__kindof NSViewController *)viewController animated:(BOOL)animated {
    NSViewController *visibleViewController = self.visibleViewController;
    [_viewControllers addObject:viewController];

    [self _transitionFromViewController:visibleViewController toViewController:viewController animated:animated push:YES];
}

- (__kindof NSViewController *)popViewControllerAnimated:(BOOL)animated {
    if ([_viewControllers count] == 1) return nil;

    NSViewController *visibleViewController = self.visibleViewController;
    [_viewControllers removeLastObject];

    [self _transitionFromViewController:visibleViewController toViewController:_viewControllers.lastObject animated:animated push:NO];

    return visibleViewController;
}

- (NSArray<__kindof NSViewController *> *)popToRootViewControllerAnimated:(BOOL)animated {
    NSViewController *rootController = _viewControllers.firstObject;
    [_viewControllers removeObject:rootController];

    NSArray<NSViewController *> *poppedViewControllers = [NSArray arrayWithArray:_viewControllers];
    _viewControllers = [NSMutableArray arrayWithObject:rootController];

    for (NSViewController *aViewController in poppedViewControllers) {
        if ([aViewController respondsToSelector:@selector(setNavigationController:)]) {
            [aViewController performSelector:@selector(setNavigationController:) withObject:nil];
        }
    }

    [self _transitionFromViewController:poppedViewControllers.lastObject toViewController:rootController animated:animated push:NO];

    return poppedViewControllers;
}

- (NSArray<__kindof NSViewController *> *)popToViewController:(__kindof NSViewController *)viewController animated:(BOOL)animated {
    NSViewController *fromViewController = self.visibleViewController;

    if (![_viewControllers containsObject:viewController] || fromViewController == viewController) {
        return [NSArray array];
    }

    NSUInteger index = [_viewControllers indexOfObject:viewController] + 1;
    NSUInteger length = [_viewControllers count] - index;
    NSRange range = NSMakeRange(index, length);
    NSArray *poppedViewControllers = [_viewControllers subarrayWithRange:range];
    [_viewControllers removeObjectsInArray:poppedViewControllers];

    for (NSViewController *aViewController in poppedViewControllers) {
        if ([aViewController respondsToSelector:@selector(setNavigationController:)]) {
            [aViewController performSelector:@selector(setNavigationController:) withObject:nil];
        }
    }

    [self _transitionFromViewController:fromViewController toViewController:viewController animated:animated push:NO];

    return poppedViewControllers;
}

- (void)_transitionFromViewController:(__kindof NSViewController *)current toViewController:(__kindof NSViewController *)next animated:(BOOL)animated push:(BOOL)push {

    // inject navigation controller
    if ([next respondsToSelector:@selector(setNavigationController:)]) {
        [next performSelector:@selector(setNavigationController:) withObject:self];
    }

    // call the delegate and push a notification
    [self navigationController:self willPopViewController:current animated:animated];
    [self navigationController:self willShowViewController:next animated:animated];

    if ([next respondsToSelector:@selector(viewWillAppear:)]) {
        [(id<LWViewController>)next viewWillAppear:animated];
    }

    if ([current respondsToSelector:@selector(viewWillDisappear:)]) {
        [(id<LWViewController>)current viewWillDisappear:animated];
    }

    NSRect bounds = self.view.bounds;
    NSRect nextStartFrame = bounds;
    NSRect nextEndFrame = bounds;
    NSRect currentEndFrame = bounds;

    [self.view addSubview:next.view];
    next.view.translatesAutoresizingMaskIntoConstraints = YES;
    next.view.autoresizingMask = self.view.autoresizingMask;
    next.view.wantsLayer = YES;

    LWNavigationControllerTransition transition = self.configuration.transition;
    LWNavigationControllerTransitionStyle transitionStyle = self.configuration.transitionStyle;

    // default animation group
    void (^animationGroup)(NSAnimationContext *context) = nil;

    switch (transitionStyle) {
        case LWNavigationControllerTransitionStyleShift: {
            switch (transition) {
                case LWNavigationControllerTransitionToLeft: {
                    currentEndFrame.origin.x = (push ? -NSWidth(bounds) : NSWidth(bounds));
                    nextStartFrame.origin.x = (push ? NSWidth(bounds) : -NSWidth(bounds));
                    break;
                }
                case LWNavigationControllerTransitionToRight: {
                    currentEndFrame.origin.x = (push ? NSWidth(bounds) : -NSWidth(bounds));
                    nextStartFrame.origin.x = (push ? -NSWidth(bounds) : NSWidth(bounds));
                    break;
                }
                case LWNavigationControllerTransitionToDown: {
                    currentEndFrame.origin.y = (push ? -NSHeight(bounds) : NSHeight(bounds));
                    nextStartFrame.origin.y = (push ? NSHeight(bounds) : -NSHeight(bounds));
                    break;
                }
                case LWNavigationControllerTransitionToUp: {
                    currentEndFrame.origin.y = (push ? NSHeight(bounds) : -NSHeight(bounds));
                    nextStartFrame.origin.y = (push ? -NSHeight(bounds) : NSHeight(bounds));
                    break;
                }
            }
            animationGroup = ^(NSAnimationContext *context) {
                context.duration = (animated ? self.configuration.transitionDuration : 0);
                context.timingFunction = self.configuration.mediaTimingFunction;
                
                [[current.view animator] setFrame:currentEndFrame];
                [[next.view animator] setFrame:nextEndFrame];
            };
            break;
        }
            
        case LWNavigationControllerTransitionStyleStack: {
            switch (transition) {
                case LWNavigationControllerTransitionToLeft: {
                    currentEndFrame.origin.x = (push ? NSMinX(bounds) : NSWidth(bounds));
                    nextStartFrame.origin.x = (push ? NSWidth(bounds) : NSMinX(bounds));
                    break;
                }
                case LWNavigationControllerTransitionToRight: {
                    currentEndFrame.origin.x = (push ? NSMinX(bounds) : -NSWidth(bounds));
                    nextStartFrame.origin.x = (push ? -NSWidth(bounds) : NSMinX(bounds));
                    break;
                }
                case LWNavigationControllerTransitionToDown: {
                    currentEndFrame.origin.y = (push ? NSMinY(bounds) : NSHeight(bounds));
                    nextStartFrame.origin.y = (push ? NSHeight(bounds) : NSMinY(bounds));
                    break;
                }
                case LWNavigationControllerTransitionToUp: {
                    currentEndFrame.origin.y = (push ? NSMinY(bounds) : -NSHeight(bounds));
                    nextStartFrame.origin.y = (push ? -NSHeight(bounds) : NSMinY(bounds));
                    break;
                }
            }
            
            [self.view bringSubViewToFront:(push ? next.view : current.view)];
            
            animationGroup = ^(NSAnimationContext *context) {
                context.duration = (animated ? self.configuration.transitionDuration : 0);
                context.timingFunction = self.configuration.mediaTimingFunction;
                
                [[current.view animator] setFrame:currentEndFrame];
                [[next.view animator] setFrame:nextEndFrame];
            };
            
            break;
        }
    }
    
    next.view.frame = nextStartFrame;
    
    __weak typeof(self) wSelf = self;
    [NSAnimationContext runAnimationGroup:animationGroup
                        completionHandler:^{
                            if ([next respondsToSelector:@selector(viewDidAppear:)]) {
                                [(id<LWViewController>)next viewDidAppear:animated];
                            }
                            [self navigationController:wSelf didShowViewController:next animated:animated];
                            
                            [current.view removeFromSuperview];

                            // remove possible injected navigation controller
                            if ([current respondsToSelector:@selector(setNavigationController:)]) {
                                [current performSelector:@selector(setNavigationController:) withObject:nil];
                            }

                            if ([current respondsToSelector:@selector(viewDidDisappear:)]) {
                                [(id<LWViewController>)current viewDidDisappear:animated];
                            }
                            [self navigationController:wSelf didPopViewController:current animated:animated];
                        }];
}

#pragma mark - Custom Accessors

- (void)setBackgroundColor:(NSColor *)backgroundColor {
    self.view.layer.backgroundColor = backgroundColor.CGColor;
}

- (__kindof NSViewController *)topViewController {
    return self.viewControllers.lastObject;
}

- (__kindof NSViewController *)visibleViewController {
    return self.viewControllers.lastObject;
}

- (NSArray<__kindof NSViewController *> *)viewControllers {
    return [NSArray arrayWithArray:_viewControllers];
}

#pragma mark - LWNavigationControllerDelegate

- (void)navigationController:(LWNavigationController *)navigationController willShowViewController:(__kindof NSViewController *)viewController animated:(BOOL)animated {
    [[NSNotificationCenter defaultCenter] postNotificationName:LWNavigationControllerWillShowViewControllerNotification object:self userInfo:@{LWNavigationControllerNotificationUserInfoKey : viewController}];
    if ([self.delegate respondsToSelector:_cmd]) {
        [self.delegate navigationController:navigationController willShowViewController:viewController animated:animated];
    }
}

- (void)navigationController:(LWNavigationController *)navigationController didShowViewController:(__kindof NSViewController *)viewController animated:(BOOL)animated {
    [[NSNotificationCenter defaultCenter] postNotificationName:LWNavigationControllerDidShowViewControllerNotification object:self userInfo:@{LWNavigationControllerNotificationUserInfoKey : viewController}];
    if ([self.delegate respondsToSelector:_cmd]) {
        [self.delegate navigationController:navigationController didShowViewController:viewController animated:animated];
    }
}

- (void)navigationController:(LWNavigationController *)navigationController willPopViewController:(__kindof NSViewController *)viewController animated:(BOOL)animated {
    [[NSNotificationCenter defaultCenter] postNotificationName:LWNavigationControllerWillPopViewControllerNotification object:self userInfo:@{LWNavigationControllerNotificationUserInfoKey : viewController}];
    if ([self.delegate respondsToSelector:_cmd]) {
        [self.delegate navigationController:navigationController willPopViewController:viewController animated:animated];
    }
}

- (void)navigationController:(LWNavigationController *)navigationController didPopViewController:(__kindof NSViewController *)viewController animated:(BOOL)animated {
    [[NSNotificationCenter defaultCenter] postNotificationName:LWNavigationControllerDidPopViewControllerNotification object:self userInfo:@{LWNavigationControllerNotificationUserInfoKey : viewController}];
    if ([self.delegate respondsToSelector:_cmd]) {
        [self.delegate navigationController:navigationController didPopViewController:viewController animated:animated];
    }
}

@end


// =====================================================================================================================
#pragma mark - NSView+LWNavigationController
@implementation NSView (LWNavigationController)
- (BOOL)hasSubView:(NSView *)theSubView {
    return [self.subviews containsObject:theSubView];
}

- (void)bringSubViewToFront:(NSView *)theSubView {
    if ([self hasSubView:theSubView]) {
        [theSubView removeFromSuperviewWithoutNeedingDisplay];
        [self addSubview:theSubView positioned:NSWindowAbove relativeTo:nil];
    }
}
@end



// =====================================================================================================================
#pragma mark - NSViewController+LWNavigationController
@implementation NSViewController (LWNavigationController)
- (LWNavigationController *)navigationController {
    return objc_getAssociatedObject(self, @selector(navigationController));
}

- (void)setNavigationController:(LWNavigationController *)navigationController {
    // The navigation controller keeps its children in _viewControllers, so a retaining back-reference
    // would close the cycle and neither side would ever be released.
    objc_setAssociatedObject(self, @selector(navigationController), navigationController, OBJC_ASSOCIATION_ASSIGN);
}
@end



// =====================================================================================================================
#pragma mark - LWNavigationControllerConfiguration
@implementation LWNavigationControllerConfiguration

+ (instancetype)defaultConfiguration {
    return [[[self class] alloc] init];
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;

    _backgroundColor     = [NSColor windowBackgroundColor];
    _transition          = LWNavigationControllerTransitionToLeft;
    _transitionStyle     = LWNavigationControllerTransitionStyleShift;
    _transitionDuration  = 0.35;
    _mediaTimingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

    return self;
}

@end
