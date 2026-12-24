
#import <XCTest/XCTest.h>
#import <AppMetricaKiwi/AppMetricaKiwi.h>
#import "AMAEventLogger.h"
#import "AMAEvent.h"
#import "AMALogSpy.h"

SPEC_BEGIN(AMAEventLoggerTests)

describe(@"AMAEventLogger", ^{

    NSString *const apiKey = @"d9b4296b-8fa1-48d1-ad58-3a40c045c4cc";
    NSString *const eventName = @"EVENT_NAME";
    AMAEventType const eventType = AMAEventTypeClient;
    NSNumber *const eventOid = @16;
    NSNumber *const sessionOid = @23;
    NSUInteger const sequenceNumber = 42;

    AMAEvent *__block event = nil;
    AMALogSpy *__block logSpy = nil;
    AMAEventLogger *__block logger = nil;

    beforeEach(^{
        event = [AMAEvent nullMock];
        [event stub:@selector(name) andReturn:eventName];
        [event stub:@selector(type) andReturn:theValue(eventType)];
        [event stub:@selector(oid) andReturn:eventOid];
        [event stub:@selector(sessionOid) andReturn:sessionOid];
        [event stub:@selector(sequenceNumber) andReturn:theValue(sequenceNumber)];

        logSpy = [[AMALogSpy alloc] init];
        [AMALogFacade stub:@selector(sharedLog) andReturn:logSpy];

        logger = [[AMAEventLogger alloc] initWithApiKey:apiKey];
    });
    afterEach(^{
        [AMALogFacade clearStubs];
    });

    AMALogMessageSpy *(^message)(NSString *) = ^(NSString *text) {
        return [AMALogMessageSpy messageWithText:text channel:@"AppMetricaCore" level:AMALogLevelInfo];
    };
    AMALogMessageSpy *(^notice)(NSString *) = ^(NSString *text) {
        return [AMALogMessageSpy messageWithText:text channel:@"AppMetricaCore" level:AMALogLevelNotify];
    };
    NSString *(^textWithApiKeySuffix)(NSString *) = ^(NSString *text) {
        return [NSString stringWithFormat:@"%@ (apiKey: d9b4296b-xxxx-xxxx-xxxx-xxxxxxxxc4cc).", text];
    };
    
    context(@"Log enabled", ^{
        beforeEach(^{
            logger.logsEnabled = YES;
        });
        NSString *(^suffixWithNullMetainfo)(NSString *, NSString *, NSString *) = ^(NSString *prefix,
                                                                                    NSString *eventName,
                                                                                    NSString *extraArguments) {
            NSString *text = [NSString stringWithFormat:@"%@ eventOid (null), sessionOid (null), "
                              "sequenceNumber (null), name '%@'%@.", prefix, eventName, extraArguments ?: @""];
            return textWithApiKeySuffix(text);
        };
        NSString *(^suffixWithPopulatedlMetainfo)(NSString *, NSString *) = ^(NSString *prefix, NSString *eventName) {
            NSString *text = [NSString stringWithFormat:@"%@ eventOid 16, sessionOid 23, "
                              "sequenceNumber 42, name '%@'.", prefix, eventName];
            return textWithApiKeySuffix(text);
        };
        context(@"Client event received", ^{
            it(@"Should log", ^{
                NSDictionary *params = @{ @"foo" : @"bar" };
                [logger logClientEventReceivedWithName:eventName parameters:params];
                NSString *expectedText = suffixWithNullMetainfo(@"Client event is received:", 
                                                                @"EVENT_NAME",
                                                                [NSString stringWithFormat:@", parameters %@", params]);
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"Profile event received", ^{
            it(@"Should log", ^{
                [logger logProfileEventReceived];
                NSString *expectedText = suffixWithNullMetainfo(@"Profile event is received:", nil, nil);
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        it(@"logs e-commerce events at notice", ^{
            [logger logECommerceEventReceived];
            NSString *expectedText = suffixWithNullMetainfo(@"E-Commerce event is received:", nil, nil);
            [[logSpy.messages should] equal:@[ notice(expectedText) ]];
        });
        context(@"Revenue event received", ^{
            it(@"Should log", ^{
                [logger logRevenueEventReceived];
                NSString *expectedText = suffixWithNullMetainfo(@"Revenue event is received:", nil, nil);
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"AdRevenue event received", ^{
            it(@"Should log", ^{
                [logger logAdRevenueEventReceived];
                NSString *expectedText = suffixWithNullMetainfo(@"AdRevenue event is received:", nil, nil);
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"Event built", ^{
            it(@"Should log", ^{
                [logger logEventBuilt:event];
                NSString *expectedText = suffixWithPopulatedlMetainfo(@"Client event is built:", @"EVENT_NAME");
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"Event saved", ^{
            it(@"Should log", ^{
                [logger logEventSaved:event];
                NSString *expectedText = suffixWithPopulatedlMetainfo(@"Client event is saved to db:", @"EVENT_NAME");
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"Event sent", ^{
            it(@"Should log", ^{
                [logger logEventSent:event];
                NSString *expectedText = suffixWithPopulatedlMetainfo(@"Client event is sent:", @"EVENT_NAME");
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"Event purged", ^{
            it(@"Should log", ^{
                [logger logEventPurged:event];
                NSString *expectedText = suffixWithPopulatedlMetainfo(@"Client event is removed from db:", @"EVENT_NAME");
                [[logSpy.messages should] equal:@[ notice(expectedText) ]];
            });
        });
        context(@"Different types", ^{
            void (^logEventSentWithType)(AMAEventType) = ^(AMAEventType eventType) {
                [event stub:@selector(type) andReturn:theValue(eventType)];
                [logger logEventSent:event];
            };
            NSString *(^textForEventWithTypeName)(NSString *) = ^(NSString *typeName) {
                NSString *text =
                [NSString stringWithFormat:@"%@ event is sent: eventOid 16, sessionOid 23, "
                 "sequenceNumber 42, name 'EVENT_NAME'.", typeName];
                return textWithApiKeySuffix(text);
            };
            it(@"Should log client event", ^{
                logEventSentWithType(AMAEventTypeClient);
                [[logSpy.messages should] equal:@[ notice(textForEventWithTypeName(@"Client")) ]];
            });
            it(@"Should log profile event", ^{
                logEventSentWithType(AMAEventTypeProfile);
                [[logSpy.messages should] equal:@[ notice(textForEventWithTypeName(@"Profile")) ]];
            });
            it(@"Should log revenue event", ^{
                logEventSentWithType(AMAEventTypeRevenue);
                [[logSpy.messages should] equal:@[ notice(textForEventWithTypeName(@"Revenue")) ]];
            });
            it(@"Should log adRevenue event", ^{
                logEventSentWithType(AMAEventTypeAdRevenue);
                [[logSpy.messages should] equal:@[ notice(textForEventWithTypeName(@"AdRevenue")) ]];
            });
            it(@"logs reported errors at notice", ^{
                logEventSentWithType(AMAEventTypeProtobufError);
                [[logSpy.messages should] equal:@[ notice(textForEventWithTypeName(@"Error")) ]];
            });
            it(@"Should log init event", ^{
                logEventSentWithType(AMAEventTypeInit);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Init")) ]];
            });
            it(@"Should log start event", ^{
                logEventSentWithType(AMAEventTypeStart);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Start")) ]];
            });
            it(@"Should log legacy referrer events by their numeric type", ^{
                logEventSentWithType((AMAEventType)5);
                NSString *text = @"Event [5] is sent: eventOid 16, sessionOid 23, "
                                  "sequenceNumber 42, name 'EVENT_NAME'.";
                [[logSpy.messages should] equal:@[ message(textWithApiKeySuffix(text)) ]];
            });
            it(@"Should alive event", ^{
                logEventSentWithType(AMAEventTypeAlive);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Alive")) ]];
            });
            it(@"Should log first event", ^{
                logEventSentWithType(AMAEventTypeFirst);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"First")) ]];
            });
            it(@"Should log open event", ^{
                logEventSentWithType(AMAEventTypeOpen);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Open")) ]];
            });
            it(@"Should log update event", ^{
                logEventSentWithType(AMAEventTypeUpdate);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Update")) ]];
            });
            it(@"Should log protobuf crash event", ^{
                logEventSentWithType(AMAEventTypeProtobufCrash);
                [[logSpy.messages should]
                 equal:@[ message(textForEventWithTypeName(@"Crash (protobuf)")) ]];
            });
            it(@"Should log ANR event", ^{
                logEventSentWithType(AMAEventTypeProtobufANR);
                [[logSpy.messages should]
                 equal:@[ message(textForEventWithTypeName(@"Application not responding (protobuf)")) ]];
            });
            it(@"Should log custom event", ^{
                logEventSentWithType(1000);
                NSString *text = @"Event [1000] is sent: eventOid 16, sessionOid 23, "
                "sequenceNumber 42, name 'EVENT_NAME'.";
                [[logSpy.messages should] equal:@[ message(textWithApiKeySuffix(text)) ]];
            });
        });
    });
    context(@"Log disabled", ^{
        NSString *(^textForEvent)(NSString *, NSString *) = ^(NSString *typeName, NSString *action) {
            NSString *text =
                [NSString stringWithFormat:@"%@ event is %@: eventOid 16, sessionOid 23, "
                                            "sequenceNumber 42, name 'EVENT_NAME'.", typeName, action];
            return textWithApiKeySuffix(text);
        };
        context(@"Received", ^{
            NSString *(^textForEventWithTypeName)(NSString *, NSString *, NSString *) = ^(NSString *typeName,
                                                                                          NSString *eventName,
                                                                                          NSString *extraArguments) {
                NSString *text =
                    [NSString stringWithFormat:@"%@ event is received: eventOid (null), sessionOid (null), "
                                                "sequenceNumber (null), name '%@'%@.", typeName, eventName, extraArguments ?: @""];
                return textWithApiKeySuffix(text);
            };
            it(@"Should log client event", ^{
                NSDictionary *params = @{ @"foo" : @"bar" };
                [logger logClientEventReceivedWithName:eventName parameters:params];
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Client", 
                                                   eventName,
                                                   [NSString stringWithFormat:@", parameters %@", params])) ]];
            });
            it(@"Should log profile event", ^{
                [logger logProfileEventReceived];
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Profile", nil, nil)) ]];
            });
            it(@"Should log revenue event", ^{
                [logger logRevenueEventReceived];
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Revenue", nil, nil)) ]];
            });
            it(@"Should log adRevenue event", ^{
                [logger logAdRevenueEventReceived];
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"AdRevenue", nil, nil)) ]];
            });
        });
        context(@"Event built", ^{
            it(@"Should log", ^{
                [logger logEventBuilt:event];
                [[logSpy.messages should] equal:@[ message(textForEvent(@"Client", @"built")) ]];
            });
        });
        context(@"Event saved", ^{
            it(@"Should log", ^{
                [logger logEventSaved:event];
                [[logSpy.messages should] equal:@[ message(textForEvent(@"Client", @"saved to db")) ]];
            });
        });
        context(@"Event sent", ^{
            it(@"Should log", ^{
                [logger logEventSent:event];
                [[logSpy.messages should] equal:@[ message(textForEvent(@"Client", @"sent")) ]];
            });
        });
        context(@"Event purged", ^{
            it(@"Should log", ^{
                [logger logEventPurged:event];
                [[logSpy.messages should] equal:@[ message(textForEvent(@"Client", @"removed from db")) ]];
            });
        });
        context(@"Different types", ^{
            void (^logEventSentWithType)(AMAEventType) = ^(AMAEventType eventType) {
                [event stub:@selector(type) andReturn:theValue(eventType)];
                [logger logEventSent:event];
            };
            NSString *(^textForEventWithTypeName)(NSString *) = ^(NSString *typeName) {
                return textForEvent(typeName, @"sent");
            };
            it(@"Should log client event", ^{
                logEventSentWithType(AMAEventTypeClient);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Client")) ]];
            });
            it(@"Should log profile event", ^{
                logEventSentWithType(AMAEventTypeProfile);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Profile")) ]];
            });
            it(@"Should log revenue event", ^{
                logEventSentWithType(AMAEventTypeRevenue);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Revenue")) ]];
            });
            it(@"Should log adRevenue event", ^{
                logEventSentWithType(AMAEventTypeAdRevenue);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"AdRevenue")) ]];
            });
            it(@"Should log init event", ^{
                logEventSentWithType(AMAEventTypeInit);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Init")) ]];
            });
            it(@"Should log start event", ^{
                logEventSentWithType(AMAEventTypeStart);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Start")) ]];
            });
            it(@"Should log legacy referrer events by their numeric type", ^{
                logEventSentWithType((AMAEventType)5);
                NSString *text = @"Event [5] is sent: eventOid 16, sessionOid 23, "
                                  "sequenceNumber 42, name 'EVENT_NAME'.";
                [[logSpy.messages should] equal:@[ message(textWithApiKeySuffix(text)) ]];
            });
            it(@"Should alive event", ^{
                logEventSentWithType(AMAEventTypeAlive);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Alive")) ]];
            });
            it(@"Should log first event", ^{
                logEventSentWithType(AMAEventTypeFirst);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"First")) ]];
            });
            it(@"Should log open event", ^{
                logEventSentWithType(AMAEventTypeOpen);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Open")) ]];
            });
            it(@"Should log update event", ^{
                logEventSentWithType(AMAEventTypeUpdate);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Update")) ]];
            });
            it(@"Should log protobuf crash event", ^{
                logEventSentWithType(AMAEventTypeProtobufCrash);
                [[logSpy.messages should] equal:@[ message(textForEventWithTypeName(@"Crash (protobuf)")) ]];
            });
            it(@"Should log ANR event", ^{
                logEventSentWithType(AMAEventTypeProtobufANR);
                [[logSpy.messages should]
                    equal:@[ message(textForEventWithTypeName(@"Application not responding (protobuf)")) ]];
            });
            it(@"Should log custom event", ^{
                logEventSentWithType(1000);
                NSString *text = @"Event [1000] is sent: eventOid 16, sessionOid 23, "
                                  "sequenceNumber 42, name 'EVENT_NAME'.";
                [[logSpy.messages should] equal:@[ message(textWithApiKeySuffix(text)) ]];
            });
        });
    });

});

SPEC_END

@interface AMAEventLogParameter : NSObject
@property (nonatomic, assign) NSUInteger descriptionCount;
@end

@implementation AMAEventLogParameter

- (NSString *)description
{
    self.descriptionCount++;
    return @"value";
}

@end

@interface AMAEventLoggerRoutingTests : XCTestCase
@end

@implementation AMAEventLoggerRoutingTests

- (void)testOnlyOptedInReporterPassesProductionFiltering
{
    NSString *identifier = NSStringFromClass(self.class);
    AMAEventLogger *first = [[AMAEventLogger alloc] initWithApiKey:NSUUID.UUID.UUIDString];
    AMAEventLogger *second = [[AMAEventLogger alloc] initWithApiKey:NSUUID.UUID.UUIDString];
    AMAEventLogParameter *parameter = [AMAEventLogParameter new];
    NSDictionary *parameters = @{ @"key" : parameter };
    first.logsEnabled = YES;
    NSMutableArray *levels = [NSMutableArray array];
    XCTestExpectation *finished = [self expectationWithDescription:@"queued event logs delivered"];
    [AMALogFacade installOutputWithIdentifier:identifier replacingOutputs:NO
                                      filter:^BOOL(NSString *channel, NSString *level) {
        return [channel isEqualToString:@"AppMetricaCore"];
    } writer:^(NSDictionary *record) {
        if ([record[@"message"] isEqual:identifier]) {
            [finished fulfill];
        }
        else if ([record[@"message"] containsString:identifier]) {
            [levels addObject:record[@"level"]];
        }
    }];
    @try {
        [AMALogFacade applyActivationLogsEnabled:@NO];
        [first logClientEventReceivedWithName:identifier parameters:nil];
        [second logClientEventReceivedWithName:identifier parameters:parameters];
        XCTAssertEqual(parameter.descriptionCount, 0u);
        [AMALogFacade applyActivationLogsEnabled:@YES];
        [second logClientEventReceivedWithName:identifier parameters:parameters];
        XCTAssertEqual(parameter.descriptionCount, 1u);
        AMALogErrorChannel(@"AppMetricaCore", @"%@", identifier);
        [self waitForExpectations:@[finished] timeout:5];
        XCTAssertEqualObjects(levels, (@[@"notice", @"info"]));
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:identifier];
        [AMALogFacade applyActivationLogsEnabled:nil];
    }
}

@end
