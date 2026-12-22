//
//  Created by Frank Gregor on 17.09.26.
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/** What happened to an object that a subscription watches. */
typedef NS_ENUM(NSInteger, LWLiveQueryEvent) {
    /** An object was created and matches the subscription. */
    LWLiveQueryEventCreate,
    /** An existing object changed so that it now matches the subscription. */
    LWLiveQueryEventEnter,
    /** An object that matches the subscription changed. */
    LWLiveQueryEventUpdate,
    /** An object changed so that it no longer matches the subscription. */
    LWLiveQueryEventLeave,
    /** An object that matched the subscription was deleted. */
    LWLiveQueryEventDelete
};

/**
 Called on the main queue whenever the server reports a change.

 @param event  What happened to the object.
 @param object The object as the server sent it, in Parse's JSON shape. It carries at least
               `objectId`, `className`, `createdAt` and `updatedAt`, plus the fields of the class.
 */
typedef void (^LWLiveQueryEventHandler)(LWLiveQueryEvent event, NSDictionary<NSString *, id> *object);


/**
 A Parse LiveQuery client: a WebSocket to the Parse server that reports changes to matching objects as
 they happen.

 This replaces the silent push notifications the app used to rely on for live updates. APNs treats a
 background push as something it may delay or drop at its own discretion, which is fine for waking an
 app and useless for keeping a list current whilst somebody watches it.

 The client is written against NSURLSessionWebSocketTask rather than ParseLiveQuery, the second product
 the Parse package ships beside ParseObjC. That one is Swift and pulls in Starscream and Bolts-Swift,
 which puts a Swift runtime and two further packages into a project that is Objective-C by choice. What
 it would hide is a handful of JSON messages, specified at
 https://github.com/parse-community/parse-server/wiki/Parse-LiveQuery-Protocol-Specification.

 Subscriptions survive a dropped connection: the client reconnects on its own and sends every
 subscription again, so callers subscribe once. What they are told is that a subscription stands again,
 because the server reports changes from that moment on and nothing from before it.

 A ping that fails, or that still has no answer when the next one is due, counts as a dropped
 connection. A connection that has gone without closing reports no error of its own.
 */
@interface LWLiveQueryClient : NSObject

+ (instancetype)sharedClient;

/** YES whilst the socket is open and the server has acknowledged the connect message. */
@property (nonatomic, readonly, getter=isConnected) BOOL connected;

/**
 Opens the connection, or does nothing when one is already open or on its way.

 Subscriptions may be registered before this is called; they are sent as soon as the server answers.
 */
- (void)connect;

/**
 Closes the connection and stops reconnecting, including a reconnect that is already waiting.
 Registered subscriptions are kept.
 */
- (void)disconnect;

/**
 Watches every object of `className` that matches `whereClause`.

 @param className   The Parse class to watch, for example `Channel`.
 @param whereClause A Parse query constraint, or nil to watch every object of the class. The keys are
                    the same ones a REST query takes, so `@{ @"isEnabled": @(YES) }` watches the
                    enabled objects and reports an object switching that flag as enter or leave.
 @param subscribed  Called on the main queue each time the server confirms the subscription, which is
                    after the first connect and after every reconnect. Nothing that changed before
                    that moment is reported, so this is where a caller catches up. May be nil, and is
                    held like the handler.
 @param handler     Called on the main queue for every change. Held for as long as the subscription
                    lives, including across disconnects, so it must not capture its owner strongly.
 */
- (void)subscribeToClassName:(NSString *)className
                       where:(nullable NSDictionary<NSString *, id> *)whereClause
                  subscribed:(nullable dispatch_block_t)subscribed
                     handler:(LWLiveQueryEventHandler)handler;

@end

NS_ASSUME_NONNULL_END
