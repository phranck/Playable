//
//  Created by Frank Gregor on 25.12.14.
//  Copyright (c) 2014 LAYERED. All rights reserved.
//

#ifndef Playable_Macros_h
#define Playable_Macros_h

#import <Foundation/Foundation.h>
#import <Availability.h>
#import <os/log.h>

// MARK: - Console Logging

/**
 Where the app's own lines go, in every configuration. The subsystem is the bundle identifier, so
 Playable and Playable Test can be told apart.

     log stream --predicate 'subsystem == "work.layered.Playable"'

 A release build says nothing under `NSLog`, so looking into a fault on a running installation meant
 building a second copy and asking somebody to swap to it. `os_log` stays in the build, costs nothing
 until somebody asks for it, and can be filtered by subsystem instead of printing everything the
 process ever said.
 */
#define LWLogSubsystem (NSBundle.mainBundle.bundleIdentifier.UTF8String ?: "work.layered.Playable")

/// The file name alone, because a full path pushes the message off the side of the line.
#define LWLogFileName ((strrchr(__FILE__, '/') ? : __FILE__ - 1) + 1)

NS_INLINE os_log_t LWLogHandle(void) {
    static os_log_t handle;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        handle = os_log_create(LWLogSubsystem, "app");
    });

    return handle;
}

// Marked public, because os_log redacts a dynamic string as <private> by default and a log of
// <private> answers nothing. Nothing that identifies a person or carries a credential is written
// through these, which is what makes that safe.
#define LWLog(aParam, ...) \
    os_log(LWLogHandle(), "%{public}s(%d): %{public}@", LWLogFileName, __LINE__, [NSString stringWithFormat:aParam, ##__VA_ARGS__])

#define LWLogInfo(aParam, ...) \
    os_log_info(LWLogHandle(), "%{public}s(%d): %{public}@", LWLogFileName, __LINE__, [NSString stringWithFormat:aParam, ##__VA_ARGS__])

#define LWLogError(aParam, ...) \
    os_log_error(LWLogHandle(), "%{public}s(%d): %{public}@", LWLogFileName, __LINE__, [NSString stringWithFormat:aParam, ##__VA_ARGS__])

// Probes for reading a layout whilst working on one, which is a thing done in Xcode and nowhere
// else. They stay out of anything that ships.
#if defined (CONFIGURATION_Debug)
    #define LWLogRect(aRect)           LWLog(@"[%s] x: %f, y: %f, width: %f, height: %f", #aRect, aRect.origin.x, aRect.origin.y, aRect.size.width, aRect.size.height)
    #define LWLogSize(aSize)           LWLog(@"[%s] width: %f, height: %f", #aSize, aSize.width, aSize.height)
    #define LWLogRange(aRange)         LWLog(@"[%s] location: %lu; length: %lu", #aRange, aRange.location, aRange.length)
    #define LWLogPoint(aPoint)         LWLog(@"[%s] x: %fu; y: %fu", #aPoint, aPoint.x, aPoint.y)
    #define LWBoolToString(boolValue)  LWLog(@"[%s] %@", #boolValue, (boolValue ? @"YES" : @"NO"))
#else
    #define LWLogRect(aRect)           ((void)0)
    #define LWLogSize(aSize)           ((void)0)
    #define LWLogRange(aRange)         ((void)0)
    #define LWLogPoint(aPoint)         ((void)0)
    #define LWBoolToString(boolValue)  ((void)0)
#endif


// MARK: - String Constants

// This #define simplifies the definition of external string constants.
#define NSSTRING_CONSTANT(var) NSString *const var = @#var

// This #define simplfies the definition of static observation contexts.
#define NSSTRING_CONTEXT(var) static NSString *var = @#var


// MARK: - Singletons

NS_INLINE NSException *LWSingletonInitException(Class singletonClass, NSString *accessorName) {
    NSString *reason = [NSString stringWithFormat:@"'%@' is a Singleton, and you must NOT init manually! Use +%@ instead.",
                        NSStringFromClass(singletonClass), accessorName];
    return [NSException exceptionWithName:NSInternalInconsistencyException reason:reason userInfo:nil];
}

/**
 Writes the shared accessor named `accessorName` plus the two initialisers that turn a manual init
 into an exception. Place it inside the `@implementation` and supply `-initSingleton`, which is where
 the class does its own setup.
 */
#define LW_SINGLETON(accessorName)                                             \
+ (instancetype)accessorName {                                                  \
    static dispatch_once_t _onceToken;                                          \
    static id _sharedInstance;                                                  \
    dispatch_once(&_onceToken, ^{                                               \
        _sharedInstance = [[self alloc] initSingleton];                         \
    });                                                                         \
    return _sharedInstance;                                                     \
}                                                                               \
                                                                                \
- (instancetype)init {                                                          \
    @throw LWSingletonInitException(self.class, @#accessorName);               \
}                                                                               \
                                                                                \
- (instancetype)initWithCoder:(NSCoder *)coder {                                \
    @throw LWSingletonInitException(self.class, @#accessorName);               \
}


// MARK: - Type Inference

#define var __auto_type
#define let const __auto_type

#endif /* Playable_Macros_h */
