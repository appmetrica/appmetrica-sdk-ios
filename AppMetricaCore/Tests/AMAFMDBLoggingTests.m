#import <XCTest/XCTest.h>
#import <AppMetricaFMDB/AppMetricaFMDB.h>
#import <AppMetricaLog/AppMetricaLog.h>
#import <sqlite3.h>

@interface AMAFMDBLoggingTests : XCTestCase
@end

@implementation AMAFMDBLoggingTests

- (NSArray<NSDictionary *> *)captureDatabaseLogs:(dispatch_block_t)operations
{
    NSString *channel = @"AppMetricaFMDB";
    NSString *identifier = NSStringFromClass(self.class);
    NSMutableArray<NSDictionary *> *records = [NSMutableArray array];
    XCTestExpectation *finished = [self expectationWithDescription:@"database logs delivered"];
    [AMALogFacade installOutputWithIdentifier:identifier replacingOutputs:NO
                                      filter:^BOOL(NSString *candidate, NSString *level) {
        return [candidate isEqualToString:channel];
    } writer:^(NSDictionary *record) {
        if ([record[@"message"] isEqual:@"barrier"]) {
            [finished fulfill];
        } else {
            [records addObject:record];
        }
    }];

    @try {
        [AMALogFacade applyActivationLogsEnabled:@NO];
        operations();
        AMALogErrorChannel(channel, @"barrier");
        [self waitForExpectations:@[finished] timeout:5];
        return [records copy];
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:identifier];
        [AMALogFacade applyActivationLogsEnabled:nil];
    }
}

- (void)testDatabaseDiagnosticsFollowActivationButSQLRequiresExplicitTracing
{
    NSArray *records = [self captureDatabaseLogs:^{
        AMAFMDatabase *db = [[AMAFMDatabase alloc] initWithPath:nil];
        XCTAssertTrue([db open]);
        XCTAssertNil([db executeQuery:@"SELECT * FROM missing_table"]);
        [AMALogFacade applyActivationLogsEnabled:@YES];
        XCTAssertNil([db executeQuery:@"SELECT * FROM missing_table"]);
        XCTAssertFalse([db executeStatements:@"INSERT INTO missing_table VALUES ('private')"]);
        [[db executeQuery:@"SELECT ?" withArgumentsInArray:@[@"private"]] close];
        db.traceExecution = YES;
        [[db executeQuery:@"SELECT ?" withArgumentsInArray:@[@"traced"]] close];

        [db close];
    }];
    XCTAssertEqualObjects([records valueForKey:@"level"], (@[@"warning", @"warning", @"notice", @"notice"]));
    NSString *messages = [[records valueForKey:@"message"] componentsJoinedByString:@"\n"];
    XCTAssertFalse([messages containsString:@"missing_table"]);
    XCTAssertFalse([messages containsString:@"private"]);
    XCTAssertTrue([messages containsString:@"SELECT ?"]);
    XCTAssertTrue([messages containsString:@"traced"]);
}

- (void)testEachFailedOpenLogsOneDatabaseError
{
    NSString *directory = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    NSString *path = [directory stringByAppendingPathComponent:@"test.db"];
    NSFileManager *files = NSFileManager.defaultManager;
    XCTAssertTrue([files createDirectoryAtPath:directory withIntermediateDirectories:NO attributes:nil error:nil]);
    AMAFMDatabaseQueue *queue = [AMAFMDatabaseQueue databaseQueueWithPath:path];
    XCTAssertNotNil(queue);
    [queue close];
    XCTAssertTrue([files removeItemAtPath:directory error:nil]);

    NSArray *records = [self captureDatabaseLogs:^{
        XCTAssertNil([AMAFMDatabaseQueue databaseQueueWithPath:path]);
        [queue inDatabase:^(AMAFMDatabase *db) {
            XCTAssertNil(db);
        }];
        AMAFMDatabasePool *pool = [AMAFMDatabasePool databasePoolWithPath:path];
        [pool inDatabase:^(AMAFMDatabase *db) {
            XCTAssertNil(db);
        }];
    }];
    NSString *message = [NSString stringWithFormat:@"Could not open database (%d): %s",
                                                   SQLITE_CANTOPEN, sqlite3_errstr(SQLITE_CANTOPEN)];
    XCTAssertEqualObjects([records valueForKey:@"level"], (@[@"error", @"error", @"error"]));
    XCTAssertEqualObjects([records valueForKey:@"message"], (@[message, message, message]));
}

- (void)testBusyAndLockedStepsLogErrorsInProduction
{
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
    AMAFMDatabase *db = [AMAFMDatabase databaseWithPath:path];
    AMAFMDatabase *other = [AMAFMDatabase databaseWithPath:path];
    @try {
        XCTAssertTrue([db open]);
        XCTAssertTrue([other open]);
        other.maxBusyRetryTimeInterval = 0;
        XCTAssertTrue([db executeUpdate:@"CREATE TABLE items (id INTEGER)"]);
        XCTAssertTrue([db executeUpdate:@"INSERT INTO items VALUES (1)"]);
        NSArray *records = [self captureDatabaseLogs:^{
            // A second writer cannot acquire the first connection's reservation.
            XCTAssertTrue([db executeUpdate:@"BEGIN IMMEDIATE"]);
            NSError *error = nil;
            XCTAssertFalse([other executeUpdate:@"INSERT INTO items VALUES (2)" values:@[] error:&error]);
            XCTAssertEqual(error.code, SQLITE_BUSY);
            XCTAssertTrue([db rollback]);

            // A live cursor prevents the same connection from dropping its table.
            AMAFMResultSet *cursor = [db executeQuery:@"SELECT * FROM items"];
            XCTAssertTrue([cursor next]);
            error = nil;
            XCTAssertFalse([db executeUpdate:@"DROP TABLE items" values:@[] error:&error]);
            XCTAssertEqual(error.code, SQLITE_LOCKED);
            [cursor close];
        }];
        XCTAssertEqualObjects([records valueForKey:@"level"], (@[@"error", @"error"]));
        NSArray *expected = @[
            [NSString stringWithFormat:@"Error calling sqlite3_step (%d: %s)", SQLITE_BUSY, sqlite3_errstr(SQLITE_BUSY)],
            [NSString stringWithFormat:@"Error calling sqlite3_step (%d: %s)", SQLITE_LOCKED, sqlite3_errstr(SQLITE_LOCKED)]
        ];
        XCTAssertEqualObjects([records valueForKey:@"message"], expected);
    } @finally {
        [db close];
        [other close];
        [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
    }
}

@end
