#import <XCTest/XCTest.h>
#import <AppMetricaLog/AppMetricaLog.h>

@interface AMALogConfiguratorTests : XCTestCase
@end

@implementation AMALogConfiguratorTests

- (void)testPublicConfiguratorKeepsApplicationOutputsAndChannelIsolation
{
    NSString *first = @"ConfiguratorTests.one";
    NSString *second = @"ConfiguratorTests.two";
    AMALogConfigurator *configurator = [AMALogConfigurator new];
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
        [configurator setChannel:first enabled:YES];
        AMALogWarnChannel(first, @"visible");
        AMALogWarnChannel(second, @"filtered");
        [configurator setChannel:first enabled:NO];
        AMALogInfoChannel(first, @"filtered");
        AMALogErrorChannel(first, @"barrier");
        [self waitForExpectations:@[finished] timeout:5];
        XCTAssertEqualObjects(messages, (@[@"error", @"notice", @"visible"]));
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:first];
        [configurator setChannel:first enabled:NO];
    }
}

@end
