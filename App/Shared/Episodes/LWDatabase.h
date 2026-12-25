//
//  LWDatabase.h
//  One SQLite file with a version.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// One row of an answer. Only valid inside the block that receives it.
@interface LWDatabaseRow : NSObject
- (instancetype)init NS_UNAVAILABLE;

/// @param column The place of the column, from 0.
/// @return The text, or `nil` for an empty field.
- (nullable NSString *)textAt:(int)column;

/// @param column The place of the column, from 0.
/// @return The number, or `nil` for an empty field.
- (nullable NSNumber *)numberAt:(int)column;

/// @param column The place of the column, from 0.
/// @return The bytes, or `nil` for an empty field.
- (nullable NSData *)dataAt:(int)column;
@end

/**
 One SQLite file that is brought up to date when it opens.

 Values only ever reach a statement bound, never as part of its text. An object belongs to one queue at a time.
 */
@interface LWDatabase : NSObject

/**
 Opens a file, or creates it, and runs the migrations it has not seen yet.

 Each migration is one transaction together with the version it leads to. After an interruption the file is as it was
 before the migration that was running, and the next start continues there.

 @param file       Where the file lies. Its folder exists.
 @param migrations Every migration ever published in its order, each as SQL statements. The version of a file is how many of them it has seen.
 @param error      What went wrong, in `LWDatabaseErrorDomain`.
 @return The database, or `nil`.
 */
+ (nullable instancetype)databaseWithFile:(NSURL *)file migrations:(NSArray<NSString *> *)migrations error:(NSError **)error;
- (instancetype)init NS_UNAVAILABLE;

/// Whether SQLite found the file damaged at any time since it was opened.
@property (nonatomic, readonly, getter=isDamaged) BOOL damaged;

/// How many rows the last statement changed.
@property (nonatomic, readonly) NSInteger changedRows;

/**
 Runs one statement.

 @param statement The SQL text with a `?` for each value.
 @param values    `NSString`, `NSNumber`, `NSData` or `NSNull` in the order of the question marks.
 @return `NO` after a failure, which is logged.
 */
- (BOOL)run:(NSString *)statement with:(NSArray *)values;

/**
 Asks for rows.

 @param statement The SQL text with a `?` for each value.
 @param values    `NSString`, `NSNumber`, `NSData` or `NSNull` in the order of the question marks.
 @param block     Receives every row in turn.
 @return `NO` after a failure, which is logged. Rows may have been delivered before it.
 */
- (BOOL)ask:(NSString *)statement with:(NSArray *)values row:(void (NS_NOESCAPE ^)(LWDatabaseRow *row))block;

/**
 Keeps all changes of a block or none of them.

 @param work Answers `NO` to take everything back.
 @return Whether the changes are kept.
 */
- (BOOL)transaction:(BOOL (NS_NOESCAPE ^)(void))work;

/// Closes the file. Every later request fails.
- (void)close;

@end

/// Errors of SQLite with its own codes.
FOUNDATION_EXPORT NSErrorDomain const LWDatabaseErrorDomain;

/// The code for a file that a newer Playable has written.
FOUNDATION_EXPORT const NSInteger LWDatabaseErrorNewer;

/**
 Tells whether a file is of no use to this Playable.

 @param error What opening it answered.
 @return `YES` for a damaged file and for one of a newer Playable, `NO` where a later try may succeed.
 */
FOUNDATION_EXPORT BOOL LWDatabaseIsUnusable(NSError *_Nullable error);

NS_ASSUME_NONNULL_END
