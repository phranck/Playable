//
//  LWDatabaseTests.m
//  The file, its versions and what happens when something breaks.
//
//  Copyright © 2026 LAYERED. All rights reserved.
//

#import <XCTest/XCTest.h>
#import "LWDatabase.h"

@interface LWDatabaseTests : XCTestCase
@property (nonatomic, strong) NSURL *file;
@end

@implementation LWDatabaseTests

- (void)setUp {
    [super setUp];
    NSURL *folder = [NSFileManager.defaultManager.temporaryDirectory URLByAppendingPathComponent:NSUUID.UUID.UUIDString];
    [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
    [self addTeardownBlock:^{ [NSFileManager.defaultManager removeItemAtURL:folder error:nil]; }];
    self.file = [folder URLByAppendingPathComponent:@"Test.sqlite"];
}

+ (NSArray<NSString *> *)migrations {
    return @[@"CREATE TABLE cup (name TEXT)", @"ALTER TABLE cup ADD COLUMN size INTEGER NOT NULL DEFAULT 3", @"CREATE TABLE plate (name TEXT)"];
}

- (LWDatabase *)openWith:(NSArray<NSString *> *)migrations {
    NSError *error = nil;
    LWDatabase *database = [LWDatabase databaseWithFile:self.file migrations:migrations error:&error];
    XCTAssertNotNil(database, @"%@", error);
    return database;
}

- (NSArray<NSString *> *)textsFrom:(LWDatabase *)database asking:(NSString *)statement {
    NSMutableArray *texts = NSMutableArray.new;
    XCTAssertTrue([database ask:statement with:@[] row:^(LWDatabaseRow *row) { [texts addObject:[row textAt:0] ?: @"-"]; }]);
    return texts;
}

- (void)testAFileOfEveryEarlierVersionIsBroughtUpToDateAndKeepsItsContent {
    NSArray *migrations = LWDatabaseTests.migrations;
    for (NSUInteger version = 1; version <= migrations.count; version++) {
        [NSFileManager.defaultManager removeItemAtURL:self.file error:nil];
        LWDatabase *old = [self openWith:[migrations subarrayWithRange:NSMakeRange(0, version)]];
        XCTAssertTrue([old run:@"INSERT INTO cup (name) VALUES (?)" with:@[@"blue"]]);
        [old close];

        LWDatabase *database = [self openWith:migrations];
        XCTAssertEqualObjects([self textsFrom:database asking:@"SELECT name || size FROM cup"], @[@"blue3"], @"from version %lu", version);
        XCTAssertEqualObjects([self textsFrom:database asking:@"SELECT name FROM plate"], @[]);
        [database close];
    }
}

- (void)testAnInterruptedMigrationLeavesTheFileAsItWasAndTheNextStartGoesOn {
    NSArray *migrations = LWDatabaseTests.migrations;
    LWDatabase *old = [self openWith:@[migrations[0]]];
    [old run:@"INSERT INTO cup (name) VALUES (?)" with:@[@"blue"]];
    [old close];

    // The second one does half of its work before it breaks.
    NSString *broken = [migrations[1] stringByAppendingString:@"; INSERT INTO missing VALUES (1)"];
    NSError *error = nil;
    NSArray *interrupted = @[migrations[0], broken, migrations[2]];
    XCTAssertNil([LWDatabase databaseWithFile:self.file migrations:interrupted error:&error]);
    XCTAssertNotNil(error);
    XCTAssertFalse(LWDatabaseIsDamaged(error), @"the file itself is fine");

    LWDatabase *database = [self openWith:migrations];
    XCTAssertEqualObjects([self textsFrom:database asking:@"SELECT name || size FROM cup"], @[@"blue3"]);
}

- (void)testAFileOfANewerVersionAndADamagedOneAreOfNoUse {
    [[self openWith:LWDatabaseTests.migrations] close];
    NSError *error = nil;
    XCTAssertNil([LWDatabase databaseWithFile:self.file migrations:@[LWDatabaseTests.migrations[0]] error:&error]);
    XCTAssertEqual(error.code, LWDatabaseErrorNewer);
    XCTAssertFalse(LWDatabaseIsDamaged(error), @"nothing is wrong with it");

    error = nil;
    [NSFileManager.defaultManager removeItemAtURL:self.file error:nil];
    [[@"" stringByPaddingToLength:9000 withString:@"not a database " startingAtIndex:0] writeToURL:self.file atomically:YES encoding:NSUTF8StringEncoding error:nil];
    XCTAssertNil([LWDatabase databaseWithFile:self.file migrations:LWDatabaseTests.migrations error:&error]);
    XCTAssertTrue(LWDatabaseIsDamaged(error));
}

- (void)testValuesOfEveryKindComeBackAndAreNeverReadAsSQL {
    LWDatabase *database = [self openWith:@[@"CREATE TABLE thing (value)"]];
    NSString *hostile = @"'); DROP TABLE thing; --";
    NSArray *values = @[hostile, @"", @"Größe 🎧", @42, @1.5, [@"abc" dataUsingEncoding:NSUTF8StringEncoding], NSNull.null];
    for (id value in values) XCTAssertTrue([database run:@"INSERT INTO thing VALUES (?)" with:@[value]]);

    NSMutableArray *read = NSMutableArray.new;
    [database ask:@"SELECT value, typeof(value) FROM thing ORDER BY rowid" with:@[] row:^(LWDatabaseRow *row) {
        NSString *type = [row textAt:1];
        id value = [type isEqualToString:@"text"] ? [row textAt:0] : [type isEqualToString:@"blob"] ? [row dataAt:0] : [row numberAt:0];
        [read addObject:value ?: NSNull.null];
    }];
    XCTAssertEqualObjects(read, values);
}

- (void)testATransactionThatIsTakenBackChangesNothing {
    LWDatabase *database = [self openWith:LWDatabaseTests.migrations];
    XCTAssertFalse([database transaction:^BOOL {
        [database run:@"INSERT INTO cup (name) VALUES (?)" with:@[@"red"]];
        return NO;
    }]);
    XCTAssertEqualObjects([self textsFrom:database asking:@"SELECT name FROM cup"], @[]);
    XCTAssertTrue([database transaction:^BOOL { return [database run:@"INSERT INTO cup (name) VALUES (?)" with:@[@"red"]]; }]);
    XCTAssertEqual(database.changedRows, 1);
    XCTAssertFalse([database run:@"INSERT INTO nowhere VALUES (1)" with:@[]]);
    XCTAssertFalse(database.isDamaged);
}

@end
