#import <XCTest/XCTest.h>
#import <AppMetricaKiwi/AppMetricaKiwi.h>
#define AMA_LOG_CHANNEL @"AMALogFacadeTests.lazy"
#import <AppMetricaLog/AppMetricaLog.h>

SPEC_BEGIN(AMALogMacroDispatchTests)

describe(@"Objective-C log macros", ^{
    __block AMALogFacade *facade;
    beforeEach(^{
        facade = [AMALogFacade mock];
        [AMALogFacade stub:@selector(sharedLog) andReturn:facade];
    });

    it(@"reports an assertion to the facade", ^{
        [[facade should] receive:@selector(reportAssertionFailureToChannel:file:function:line:format:)];
        AMALogAssertChannel(@"test", @"broken invariant");
    });

    it(@"logs an ordinary error without reporting an assertion", ^{
        [[facade should] receive:@selector(logMessageToChannel:level:file:function:line:addBacktrace:format:)];
        AMALogErrorChannel(@"test", @"ordinary error");
    });
});

SPEC_END

@interface AMALogFacadeTests : XCTestCase
@end

@implementation AMALogFacadeTests

- (void)testLazyMacroBuildsOneMessageOnTheCallerAfterLevelFiltering
{
    NSArray *identifiers = @[@"lazy.first", @"lazy.second"];
    NSMutableArray<XCTestExpectation *> *deliveries = [NSMutableArray array];
    NSString *function = @(__PRETTY_FUNCTION__);
    NSThread *caller = NSThread.currentThread;
    __block NSUInteger evaluations = 0;
    __block NSUInteger callLine = 0;
    NSString *(^provider)(void) = ^NSString *{
        XCTAssertEqual(NSThread.currentThread, caller);
        evaluations++;
        return @"event";
    };
    @try {
        for (NSString *identifier in identifiers) {
            XCTestExpectation *delivered = [self expectationWithDescription:identifier];
            [deliveries addObject:delivered];
            [AMALogFacade installOutputWithIdentifier:identifier replacingOutputs:NO
                                              filter:^BOOL(NSString *channel, NSString *level) {
                return [channel isEqualToString:AMA_LOG_CHANNEL];
            } writer:^(NSDictionary *record) {
                XCTAssertEqualObjects(record[@"message"], @"event");
                XCTAssertEqualObjects(record[@"level"], @"notice");
                XCTAssertEqualObjects(record[@"file"], @"AMALogFacadeTests.m");
                XCTAssertEqualObjects(record[@"function"], function);
                XCTAssertEqualObjects(record[@"line"], @(callLine));
                [delivered fulfill];
            }];
        }
        AMALogLazy(AMALogLevelInfo, provider);
        XCTAssertEqual(evaluations, 0u);

        callLine = __LINE__ + 1;
        AMALogLazy(AMALogLevelNotify, provider);
        XCTAssertEqual(evaluations, 1u);
        [self waitForExpectations:deliveries timeout:5];
    } @finally {
        for (NSString *identifier in identifiers) {
            [AMALogFacade removeOutputWithIdentifier:identifier];
        }
    }
}

- (void)testChannelPresetsPreserveOutputsAndChannelIsolation
{
    NSString *first = @"AMALogFacadeTests.one";
    NSString *second = @"AMALogFacadeTests.two";
    NSMutableArray *messages = [NSMutableArray array];
    XCTestExpectation *finished = [self expectationWithDescription:@"queued records delivered"];
    [AMALogFacade installOutputWithIdentifier:first replacingOutputs:NO filter:^BOOL(NSString *channel, NSString *level) {
        return [channel isEqualToString:first] || [channel isEqualToString:second];
    } writer:^(NSDictionary *entry) {
        if ([entry[@"message"] isEqual:@"barrier"]) { [finished fulfill]; }
        else { [messages addObject:entry[@"message"]]; }
    }];
    @try {
        AMALogInfoChannel(first, @"filtered");
        AMALogErrorChannel(first, @"error");
        AMALogNotifyChannel(second, @"notice");
        [AMALogFacade setChannel:first enabled:YES];
        AMALogWarnChannel(first, @"visible");
        AMALogWarnChannel(second, @"filtered");
        [AMALogFacade setChannel:first enabled:NO];
        AMALogInfoChannel(first, @"filtered");
        AMALogErrorChannel(first, @"barrier");
        [self waitForExpectations:@[finished] timeout:5];
        XCTAssertEqualObjects(messages, (@[@"error", @"notice", @"visible"]));
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:first];
        [AMALogFacade setChannel:first enabled:NO];
    }
}

- (void)testPublicMacrosPreserveChannelLevelFormatAndBacktraceGate
{
    NSString *channel = @"AMALogFacadeTests.macros";
    NSMutableArray<NSDictionary *> *records = [NSMutableArray array];
    XCTestExpectation *finished = [self expectationWithDescription:@"all macro records delivered"];
    [AMALogFacade installOutputWithIdentifier:channel replacingOutputs:NO
                                      filter:^BOOL(NSString *candidate, NSString *level) {
        return [candidate isEqualToString:channel];
    } writer:^(NSDictionary *record) {
        if ([record[@"message"] isEqual:@"barrier"]) { [finished fulfill]; }
        else { [records addObject:record]; }
    }];
    @try {
        [AMALogFacade setChannel:channel enabled:YES];
        AMALogInfoChannel(channel, @"%d:%@", 7, @"offline");
        AMALogWarnChannel(channel, @"warn");
        AMALogNotifyChannel(channel, @"notice");
        NSUInteger assertionLine = __LINE__ + 1;
        AMALogAssertChannel(channel, @"assert %d:%@", 42, @"missing");
        AMALogErrorChannel(channel, @"error");
        AMALogBacktraceChannel(channel, @"trace");
        AMALogErrorChannel(channel, @"barrier");
        [self waitForExpectations:@[finished] timeout:5];
        NSArray *expected = @[@"info", @"warning", @"notice", @"error", @"error"];
#if AMA_ALLOW_BACKTRACE_LOG
        expected = [expected arrayByAddingObject:@"info"];
        XCTAssertNotNil(records.lastObject[@"backtrace"]);
#endif
        XCTAssertEqualObjects([records valueForKey:@"level"], expected);
        if (records.count < 4) { return; }
        NSDictionary *assertion = records[3];
        XCTAssertEqualObjects(assertion[@"channel"], channel);
        XCTAssertEqualObjects(assertion[@"message"], @"assert 42:missing");
        XCTAssertEqualObjects(assertion[@"file"], @"AMALogFacadeTests.m");
        XCTAssertEqualObjects(assertion[@"line"], @(assertionLine));
        XCTAssertEqualObjects(assertion[@"function"], @(__PRETTY_FUNCTION__));
        XCTAssertEqualObjects(records.firstObject[@"message"], @"7:offline");
        XCTAssertEqualObjects(records.firstObject[@"file"], @"AMALogFacadeTests.m");
        XCTAssertNil(records.firstObject[@"backtrace"]);
        XCTAssertNotNil(records.firstObject[@"function"]);
        XCTAssertGreaterThan([records.firstObject[@"line"] integerValue], 0);
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:channel];
        [AMALogFacade setChannel:channel enabled:NO];
    }
}

- (void)testNamedOutputCanBeReplacedFilteredAndRemoved
{
    NSString *channel = @"AMALogFacadeTests.named";
    XCTestExpectation *finished = [self expectationWithDescription:@"pending error delivered"];
    NSMutableArray<NSDictionary *> *records = [NSMutableArray array];
    BOOL (^filter)(NSString *, NSString *) = ^BOOL(NSString *candidate, NSString *level) {
        return [candidate isEqualToString:channel] && [level isEqualToString:@"error"];
    };
    [AMALogFacade installOutputWithIdentifier:channel replacingOutputs:NO filter:filter
                                       writer:^(NSDictionary *entry) { XCTFail(@"Replaced output received a record"); }];
    @try {
        [AMALogFacade installOutputWithIdentifier:channel replacingOutputs:NO filter:filter
                                           writer:^(NSDictionary *entry) { [records addObject:entry]; [finished fulfill]; }];
        AMALogNotifyChannel(channel, @"filtered");
        [[AMALogFacade sharedLog] logMessageToChannel:channel level:AMALogLevelError
                                                file:"path/Origin.m" function:"method" line:42
                                        addBacktrace:YES message:@"offline"];
        [AMALogFacade removeOutputWithIdentifier:channel];
        AMALogErrorChannel(channel, @"removed");
        [self waitForExpectations:@[finished] timeout:5];
        XCTAssertEqual(records.count, 1u);
        NSDictionary *entry = records.firstObject;
        XCTAssertEqualObjects(entry[@"message"], @"offline");
        XCTAssertEqualObjects(entry[@"channel"], channel);
        XCTAssertEqualObjects(entry[@"file"], @"Origin.m");
        XCTAssertEqualObjects(entry[@"function"], @"method");
        XCTAssertEqualObjects(entry[@"line"], @42);
        XCTAssertNotNil(entry[@"backtrace"]);
        XCTAssertNotNil(entry[@"timestamp"]);
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:channel];
    }
}
@end
