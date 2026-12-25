//
//  LWDatabase.m
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <sqlite3.h>
#import "LWDatabase.h"
#import "Macros.h"

NSErrorDomain const LWDatabaseErrorDomain = @"LWDatabaseErrorDomain";
const NSInteger LWDatabaseErrorNewer = -1;

/// How long a statement waits for another process, in milliseconds.
static const int kPatience = 5000;

BOOL LWDatabaseIsUnusable(NSError *error) {
    if (![error.domain isEqualToString:LWDatabaseErrorDomain]) return NO;
    return error.code == LWDatabaseErrorNewer || error.code == SQLITE_CORRUPT || error.code == SQLITE_NOTADB;
}

@interface LWDatabaseRow ()
- (instancetype)initWithStatement:(sqlite3_stmt *)statement NS_DESIGNATED_INITIALIZER;
@end

@implementation LWDatabaseRow {
    sqlite3_stmt *_statement;
}

- (instancetype)initWithStatement:(sqlite3_stmt *)statement {
    if (!(self = [super init])) return nil;
    _statement = statement;
    return self;
}

- (BOOL)isEmptyAt:(int)column { return sqlite3_column_type(_statement, column) == SQLITE_NULL; }

- (NSString *)textAt:(int)column {
    if ([self isEmptyAt:column]) return nil;
    const unsigned char *text = sqlite3_column_text(_statement, column);
    if (!text) return nil;
    return [[NSString alloc] initWithBytes:text length:(NSUInteger)sqlite3_column_bytes(_statement, column) encoding:NSUTF8StringEncoding];
}

- (NSNumber *)numberAt:(int)column {
    if ([self isEmptyAt:column]) return nil;
    return sqlite3_column_type(_statement, column) == SQLITE_INTEGER ? @(sqlite3_column_int64(_statement, column))
                                                                     : @(sqlite3_column_double(_statement, column));
}

- (NSData *)dataAt:(int)column {
    if ([self isEmptyAt:column]) return nil;
    return [NSData dataWithBytes:sqlite3_column_blob(_statement, column) length:(NSUInteger)sqlite3_column_bytes(_statement, column)];
}

@end

@implementation LWDatabase {
    sqlite3 *_connection;
    /// Every statement that was used before, by its text. An `NSValue` keeps the pointer.
    NSMutableDictionary<NSString *, NSValue *> *_statements;
}

+ (instancetype)databaseWithFile:(NSURL *)file migrations:(NSArray<NSString *> *)migrations error:(NSError **)error {
    LWDatabase *database = [[self alloc] initWithFile:file];
    if ([database open:file] && [database migrate:migrations error:error]) return database;

    if (error && !*error) *error = [database lastError];
    [database close];
    return nil;
}

- (instancetype)initWithFile:(NSURL *)file {
    if (!(self = [super init])) return nil;
    _statements = NSMutableDictionary.new;
    return self;
}

- (void)dealloc { [self close]; }

- (void)close {
    for (NSValue *statement in _statements.allValues) sqlite3_finalize(statement.pointerValue);
    [_statements removeAllObjects];
    sqlite3_close_v2(_connection);
    _connection = NULL;
}

- (BOOL)open:(NSURL *)file {
    // Only one queue at a time uses the connection, so SQLite needs no locks of its own.
    int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX;
    if (sqlite3_open_v2(file.fileSystemRepresentation, &_connection, flags, NULL) != SQLITE_OK) return [self fail:@"open"];

    sqlite3_extended_result_codes(_connection, 0);
    sqlite3_busy_timeout(_connection, kPatience);
    sqlite3_db_config(_connection, SQLITE_DBCONFIG_DEFENSIVE, 1, NULL);
    return [self execute:@"PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON; PRAGMA trusted_schema = OFF"];
}

// MARK: - Versions

- (BOOL)migrate:(NSArray<NSString *> *)migrations error:(NSError **)error {
    __block NSInteger version = 0;
    if (![self ask:@"PRAGMA user_version" with:@[] row:^(LWDatabaseRow *row) { version = [row numberAt:0].integerValue; }]) return NO;

    if (version > (NSInteger)migrations.count) {
        if (error) *error = [NSError errorWithDomain:LWDatabaseErrorDomain code:LWDatabaseErrorNewer userInfo:nil];
        return NO;
    }
    for (NSUInteger next = (NSUInteger)MAX(version, 0); next < migrations.count; next++) {
        __block NSError *cause = nil;
        BOOL isDone = [self transaction:^BOOL {
            // The version takes no bound value. It is a count and nothing from outside.
            NSString *mark = [NSString stringWithFormat:@"PRAGMA user_version = %lu", (unsigned long)next + 1];
            if ([self execute:migrations[next]] && [self execute:mark]) return YES;
            // Taking back forgets what went wrong.
            cause = [self lastError];
            return NO;
        }];
        if (!isDone) {
            if (error) *error = cause ?: [self lastError];
            return NO;
        }
    }
    return YES;
}

// MARK: - Statements

- (NSError *)lastError {
    NSString *text = _connection ? @(sqlite3_errmsg(_connection)) : @"closed";
    int code = _connection ? sqlite3_errcode(_connection) & 0xff : SQLITE_MISUSE;
    return [NSError errorWithDomain:LWDatabaseErrorDomain code:code userInfo:@{NSLocalizedDescriptionKey: text}];
}

/// Notes a failure. The texts of SQLite name tables and columns but never a value.
- (BOOL)fail:(NSString *)what {
    NSError *error = [self lastError];
    if (LWDatabaseIsUnusable(error)) _damaged = YES;
    LWLogError(@"database: %@ failed with %ld, %@", what, (long)error.code, error.localizedDescription);
    return NO;
}

/// Runs statements without values, which are part of this app.
- (BOOL)execute:(NSString *)statements {
    if (_connection && sqlite3_exec(_connection, statements.UTF8String, NULL, NULL, NULL) == SQLITE_OK) return YES;
    return [self fail:@"execute"];
}

- (sqlite3_stmt *)statement:(NSString *)text with:(NSArray *)values {
    if (!_connection) return NULL;

    sqlite3_stmt *statement = _statements[text].pointerValue;
    if (!statement) {
        if (sqlite3_prepare_v3(_connection, text.UTF8String, -1, SQLITE_PREPARE_PERSISTENT, &statement, NULL) != SQLITE_OK) return NULL;
        _statements[text] = [NSValue valueWithPointer:statement];
    }
    NSAssert(sqlite3_bind_parameter_count(statement) == (int)values.count, @"%@ needs another number of values", text);

    int place = 1;
    for (id value in values) {
        int result;
        if ([value isKindOfClass:NSString.class]) {
            NSData *bytes = [value dataUsingEncoding:NSUTF8StringEncoding allowLossyConversion:YES];
            result = sqlite3_bind_text(statement, place, bytes.length ? bytes.bytes : "", (int)bytes.length, SQLITE_TRANSIENT);
        }
        else if ([value isKindOfClass:NSData.class]) {
            result = sqlite3_bind_blob(statement, place, [value bytes], (int)[value length], SQLITE_TRANSIENT);
        }
        else if (![value isKindOfClass:NSNumber.class]) result = sqlite3_bind_null(statement, place);
        else if (CFNumberIsFloatType((__bridge CFNumberRef)value)) result = sqlite3_bind_double(statement, place, [value doubleValue]);
        else result = sqlite3_bind_int64(statement, place, [value longLongValue]);
        if (result != SQLITE_OK) return NULL;
        place++;
    }
    return statement;
}

- (BOOL)run:(NSString *)statement with:(NSArray *)values { return [self ask:statement with:values row:^(LWDatabaseRow *row) {}]; }

- (BOOL)ask:(NSString *)text with:(NSArray *)values row:(void (NS_NOESCAPE ^)(LWDatabaseRow *))block {
    sqlite3_stmt *statement = [self statement:text with:values];
    if (!statement) return [self fail:text];

    LWDatabaseRow *row = [[LWDatabaseRow alloc] initWithStatement:statement];
    int result;
    while ((result = sqlite3_step(statement)) == SQLITE_ROW) @autoreleasepool { block(row); }
    BOOL isDone = result == SQLITE_DONE || [self fail:text];
    sqlite3_reset(statement);
    sqlite3_clear_bindings(statement);
    return isDone;
}

- (NSInteger)changedRows { return _connection ? sqlite3_changes(_connection) : 0; }

- (BOOL)transaction:(BOOL (NS_NOESCAPE ^)(void))work {
    if (![self execute:@"BEGIN IMMEDIATE"]) return NO;
    if (work() && [self execute:@"COMMIT"]) return YES;

    // Some failures end the transaction by themselves.
    if (_connection && !sqlite3_get_autocommit(_connection)) [self execute:@"ROLLBACK"];
    return NO;
}

@end
