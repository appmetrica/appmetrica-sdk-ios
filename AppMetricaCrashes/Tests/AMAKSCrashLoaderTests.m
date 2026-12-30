#import <AppMetricaKiwi/AppMetricaKiwi.h>

#import <AppMetricaTestUtils/AppMetricaTestUtils.h>
#import <AppMetricaCoreExtension/AppMetricaCoreExtension.h>
#import <KSCrashConfiguration.h>
#import <KSCrashReport.h>
#import <KSCrashReportWriter.h>

#import "AMAKSCrashLoader.h"
#import "AMAKSCrash.h"
#import "AMAKSCrashImports.h"

#import "AMAKSCrashReportDecoder.h"
#import "AMACrashSafeTransactor.h"
#import "AMAAppMetricaCrashes.h"
#import "AMACrashContext.h"
#import "AMADecodedCrash.h"
#import "AMAUnhandledCrashDetector.h"

static BOOL g_AMAKSCrashLoaderTestsClientCallbackCalled = NO;
static const char *g_AMAKSCrashLoaderTestsBeginObjectName = NULL;
static const char *g_AMAKSCrashLoaderTestsStringKey = NULL;
static const char *g_AMAKSCrashLoaderTestsStringValue = NULL;
static NSUInteger g_AMAKSCrashLoaderTestsEndContainerCount = 0;

static void AMAKSCrashLoaderTestsResetCallbackState(void)
{
    g_AMAKSCrashLoaderTestsClientCallbackCalled = NO;
    g_AMAKSCrashLoaderTestsBeginObjectName = NULL;
    g_AMAKSCrashLoaderTestsStringKey = NULL;
    g_AMAKSCrashLoaderTestsStringValue = NULL;
    g_AMAKSCrashLoaderTestsEndContainerCount = 0;
}

static void AMAKSCrashLoaderTestsClientCallback(const AMAAppMetricaCrashErrorEnvironmentWriter *writer)
{
    g_AMAKSCrashLoaderTestsClientCallbackCalled = YES;
    AMAAppMetricaCrashErrorEnvironmentWriterAddStringValue(writer, "callback_key", "callback_value");
}

static void AMAKSCrashLoaderTestsInvalidInputCallback(const AMAAppMetricaCrashErrorEnvironmentWriter *writer)
{
    g_AMAKSCrashLoaderTestsClientCallbackCalled = YES;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wnonnull"
    AMAAppMetricaCrashErrorEnvironmentWriterAddStringValue(writer, NULL, "value");
    AMAAppMetricaCrashErrorEnvironmentWriterAddStringValue(writer, "", "value");
    AMAAppMetricaCrashErrorEnvironmentWriterAddStringValue(writer, "key", NULL);
#pragma clang diagnostic pop
}

static void AMAKSCrashLoaderTestsBeginObject(__unused const KSCrashReportWriter *writer, const char *name)
{
    g_AMAKSCrashLoaderTestsBeginObjectName = name;
}

static void AMAKSCrashLoaderTestsEndContainer(__unused const KSCrashReportWriter *writer)
{
    g_AMAKSCrashLoaderTestsEndContainerCount += 1;
}

static void AMAKSCrashLoaderTestsAddStringElement(__unused const KSCrashReportWriter *writer,
                                                  const char *name,
                                                  const char *value)
{
    g_AMAKSCrashLoaderTestsStringKey = name;
    g_AMAKSCrashLoaderTestsStringValue = value;
}

@interface AMAKSCrashLoader ()

- (void)handleCrashReports:(NSArray *)reportIDs;

@end

@interface AMAKSCrashLoader (Tests)

@property (nonatomic, strong) NSMutableDictionary *decoders;
@end

@implementation AMAKSCrashLoader (Tests)

@dynamic decoders;
@end

SPEC_BEGIN(AMAKSCrashLoaderTests)

describe(@"AMAKSCrashLoader", ^{
    
    __block AMACrashSafeTransactor *transactor;
    __block KSCrash *ksCrash;
    __block KSCrashReportStore *reportStore;
    __block NSString *storePath;
    
    beforeEach(^{
        storePath = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSUUID UUID].UUIDString];
        [AMAKSCrash stub:@selector(crashesPath) andReturn:storePath];
        reportStore = [KSCrashReportStore nullMock];
        ksCrash = [KSCrash nullMock];
        [KSCrash stub:@selector(sharedInstance) andReturn:ksCrash];
        [ksCrash stub:@selector(installWithConfiguration:error:) withBlock:^id(NSArray *params) {
            [ksCrash stub:@selector(reportStore) andReturn:reportStore];
            return theValue(YES);
        }];

        transactor = [AMACrashSafeTransactor mock];
        
        [transactor stub:@selector(processTransactionWithID:name:transaction:)
               withBlock:^id(NSArray *params) {
            dispatch_block_t block = params[2];
            block();
            return nil;
        }];
        
        [transactor stub:@selector(processTransactionWithID:name:transaction:rollback:)
               withBlock:^id(NSArray *params) {
            dispatch_block_t block = params[2];
            block();
            return nil;
        }];
        
        [transactor stub:@selector(processTransactionWithID:name:rollbackContext:transaction:rollback:)
               withBlock:^id(NSArray *params) {
            dispatch_block_t block = params[3];
            block();
            return nil;
        }];
    });
    
    afterEach(^{
        [AMAKSCrash clearStubs];
        [KSCrash clearStubs];
        [[NSFileManager defaultManager] removeItemAtPath:storePath error:NULL];
    });

    context(@"Crash context", ^{
        NSDictionary *context = @{ @"a" : @"b" };

        it(@"Should set context", ^{
            [ksCrash stub:@selector(userInfo)];
            [[ksCrash should] receive:@selector(setUserInfo:) withArguments:context];
            [AMAKSCrashLoader addCrashContext:context];

            [ksCrash stub:@selector(userInfo) andReturn:context];
            NSDictionary *crashContext = [AMAKSCrashLoader crashContext];
            [[crashContext should] equal:context];
        });

        it(@"Should set context to KSCrash userInfo", ^{
            [ksCrash stub:@selector(userInfo)];
            [ksCrash stub:@selector(setUserInfo:)];
            [[ksCrash should] receive:@selector(setUserInfo:) withArguments:context];
            [AMAKSCrashLoader addCrashContext:context];
        });

        it(@"Should return KSCrash userInfo as crash context", ^{
            [ksCrash stub:@selector(userInfo) andReturn:context];
            [[[AMAKSCrashLoader crashContext] should] equal:context];
        });

        it(@"Should not overwrite userInfo, but append context data", ^{
            NSDictionary *userInfo = @{ @"a" : @"b" };
            NSDictionary *crashContext = @{ @"c" : @"d" };
            [ksCrash stub:@selector(userInfo) andReturn:userInfo];

            NSMutableDictionary *resultDictionary = [userInfo mutableCopy];
            [resultDictionary addEntriesFromDictionary:crashContext];

            [[ksCrash should] receive:@selector(setUserInfo:) withArguments:resultDictionary];

            [AMAKSCrashLoader addCrashContext:crashContext];
        });

        it(@"Should not modify context if nil is passed", ^{
            [[ksCrash shouldNot] receive:@selector(setUserInfo:)];
            [AMAKSCrashLoader addCrashContext:nil];
        });

        it(@"Should overwrite with new values", ^{
            NSDictionary *userInfo = @{ @"a" : @"b", @"c" : @"d" };
            NSDictionary *crashContext = @{ @"c" : @"g" };
            [ksCrash stub:@selector(userInfo) andReturn:userInfo];

            NSDictionary *resultDictionary = @{ @"a" : @"b", @"c" : @"g" };

            [[ksCrash should] receive:@selector(setUserInfo:) withArguments:resultDictionary];

            [AMAKSCrashLoader addCrashContext:crashContext];
        });
    });
    context(@"Synchronous Load Crash Reports", ^{
        let(unhandledCrashDetector, ^{ return [AMAUnhandledCrashDetector nullMock]; });
        let(crashLoaderDelegate, ^{ return [KWMock nullMockForProtocol:@protocol(AMACrashLoaderDelegate)]; });
        let(crashReports, ^{ return @[ [AMADecodedCrash nullMock], [AMADecodedCrash nullMock] ]; });
        let(crashLoader, ^{
            AMAKSCrashLoader *loader = [[AMAKSCrashLoader alloc] initWithUnhandledCrashDetector:unhandledCrashDetector
                                                                                 transactor:transactor];
            loader.delegate = crashLoaderDelegate;
            [loader enableRequiredMonitoring];
            return loader;
        });
        afterEach(^{
            [AMAKSCrashReportDecoder clearStubs];
        });
        
        NSNumber *const crashID = @23;
        NSArray *const crashIDs = @[crashID];
      
        it(@"Should return decoded crash reports", ^{
            [reportStore stub:@selector(reportIDs) andReturn:crashIDs];
            AMAKSCrashReportDecoder *decoder = [AMAKSCrashReportDecoder nullMock];
            [AMAKSCrashReportDecoder stub:@selector(alloc) andReturn:decoder];
            [decoder stub:@selector(initWithCrashID:) andReturn:decoder];
            [decoder stub:@selector(decode:) withBlock:^id(NSArray *params) {
                for (AMADecodedCrash *crash in crashReports) {
                    [crashLoader crashReportDecoder:decoder didDecodeCrash:crash withError:nil];
                }
                return nil;
            }];
            
            NSArray *result = [crashLoader syncLoadCrashReports];
            
            [[result should] equal:crashReports];
        });

        it(@"Should handle decoding errors gracefully", ^{
            [reportStore stub:@selector(reportIDs) andReturn:crashIDs];
            AMAKSCrashReportDecoder *decoder = [AMAKSCrashReportDecoder nullMock];
            [AMAKSCrashReportDecoder stub:@selector(alloc) andReturn:decoder];
            [decoder stub:@selector(initWithCrashID:) andReturn:decoder];
            
            NSError *error = [NSError errorWithDomain:@"TestDomain" code:400 userInfo:nil];
            [decoder stub:@selector(decode:) withBlock:^id(NSArray *params) {
                [crashLoader crashReportDecoder:decoder didDecodeCrash:nil withError:error];
                return nil;
            }];
            
            NSArray *result = [crashLoader syncLoadCrashReports];
            
            [[result should] beEmpty];
        });
        
        it(@"Should return an empty array if no reports are available", ^{
            [reportStore stub:@selector(reportIDs) andReturn:@[]];
            
            NSArray *result = [crashLoader syncLoadCrashReports];
            
            [[result should] beEmpty];
        });
        
        it(@"Should purge successfully processed reports", ^{
            [reportStore stub:@selector(reportIDs)andReturn:crashIDs times:@1 afterThatReturn:@[]]; // Simulating deletion
            [[reportStore should] receive:@selector(deleteReportWithID:)
                            withArguments:theValue(crashID.integerValue)];

            [crashLoader syncLoadCrashReports];
        });
    });
    context(@"Load crash reports", ^{
        AMAUnhandledCrashDetector __block *unhandledCrashDetector;
        AMAKSCrashLoader __block *crashLoader;
        id __block crashLoaderDelegate;
        NSNumber *crashID = @23;

        BOOL (^writeStoreFile)(NSString *, NSString *) = ^BOOL(NSString *relativePath, NSString *value) {
            NSString *filePath = [storePath stringByAppendingPathComponent:relativePath];
            return [[NSFileManager defaultManager] createDirectoryAtPath:filePath.stringByDeletingLastPathComponent
                                             withIntermediateDirectories:YES attributes:nil error:NULL] &&
                [value writeToFile:filePath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        };
        BOOL (^storeFileExists)(NSString *) = ^BOOL(NSString *relativePath) {
            return [[NSFileManager defaultManager] fileExistsAtPath:[storePath stringByAppendingPathComponent:relativePath]];
        };
        
        beforeEach(^{
            unhandledCrashDetector = [AMAUnhandledCrashDetector nullMock];
            crashLoader = [[AMAKSCrashLoader alloc] initWithUnhandledCrashDetector:unhandledCrashDetector
                                                                      transactor:transactor];
            crashLoaderDelegate = [KWMock nullMockForProtocol:@protocol(AMACrashLoaderDelegate)];
            crashLoader.delegate = crashLoaderDelegate;
            crashLoader.isUnhandledCrashDetectingEnabled = YES;
        });

        it(@"Should publish the full nested context before monitoring starts", ^{
            __block NSDictionary *userInfo = @{ @"existing" : @"client" };
            [ksCrash stub:@selector(userInfo) withBlock:^id(__unused NSArray *params) {
                return userInfo;
            }];
            [ksCrash stub:@selector(setUserInfo:) withBlock:^id(NSArray *params) {
                userInfo = params.firstObject;
                return nil;
            }];

            NSDictionary *environment = @{ @"key" : @"value" };
            [AMAKSCrashLoader addCrashContext:@{ kAMACrashContextErrorEnvironmentKey : environment }];
            [AMAKSCrashLoader addCrashContext:@{ kAMACrashContextAppStateKey : @{ @"v" : @"1" } }];
            NSDictionary *expected = @{ @"existing" : @"client", kAMACrashContextErrorEnvironmentKey : environment,
                                        kAMACrashContextAppStateKey : @{ @"v" : @"1" } };
            [[userInfo should] equal:expected];
            [crashLoader enableCrashMonitoring];
            [[userInfo should] equal:expected];
        });

        it(@"Should skip report loading if installation fails without a report store", ^{
            [ksCrash stub:@selector(installWithConfiguration:error:) andReturn:theValue(NO)];
            [ksCrash stub:@selector(reportStore) andReturn:nil];
            [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonCrash)];
            [[transactor shouldNot] receive:@selector(processTransactionWithID:name:transaction:rollback:)];

            [crashLoader enableCrashLoader];
            [[crashLoader.crashedLastLaunch should] equal:@NO];
            [crashLoader loadCrashReports];
            [[[crashLoader syncLoadCrashReports] should] beEmpty];
        });

        it(@"Should set correct required monitoring in KSCrash", ^{
            KWCaptureSpy *configSpy = [ksCrash captureArgument:@selector(installWithConfiguration:error:) atIndex:0];

            [ksCrash stub:@selector(installWithConfiguration:error:) andReturn:theValue(YES)];

            [[ksCrash should] receive:@selector(installWithConfiguration:error:)];
            
            [crashLoader enableRequiredMonitoring];

            KSCrashConfiguration *capturedConfig = configSpy.argument;
            [[theValue(capturedConfig.monitors) should] equal:theValue(KSCrashMonitorTypeRequired)];

            [[theValue(capturedConfig.enableMemoryIntrospection) should] equal:theValue(NO)];
            [[theValue(capturedConfig.enableQueueNameSearch) should] equal:theValue(NO)];
            [[theValue(capturedConfig.isWritingReportCallback == NULL) should] beYes];
        });

        context(@"Crash error environment callback", ^{
            KSCrashConfiguration *(^installWithCallback)(AMAAppMetricaCrashErrorEnvironmentCallback callback) =
                ^KSCrashConfiguration *(AMAAppMetricaCrashErrorEnvironmentCallback callback) {
                    KWCaptureSpy *configSpy = [ksCrash captureArgument:@selector(installWithConfiguration:error:)
                                                               atIndex:0];
                    [ksCrash stub:@selector(installWithConfiguration:error:) andReturn:theValue(YES)];
                    crashLoader.crashErrorEnvironmentCallback = callback;

                    [crashLoader enableRequiredMonitoring];

                    return configSpy.argument;
                };

            KSCrashReportWriter (^testWriter)(void) = ^KSCrashReportWriter {
                KSCrashReportWriter writer = { 0 };
                writer.beginObject = AMAKSCrashLoaderTestsBeginObject;
                writer.endContainer = AMAKSCrashLoaderTestsEndContainer;
                writer.addStringElement = AMAKSCrashLoaderTestsAddStringElement;
                return writer;
            };

            KSCrash_ExceptionHandlingPlan (^testPlan)(BOOL) = ^KSCrash_ExceptionHandlingPlan(BOOL recrash) {
                return (KSCrash_ExceptionHandlingPlan) {
                    .shouldRecordAllThreads = YES,
                    .shouldWriteReport = YES,
                    .isFatal = YES,
                    .requiresAsyncSafety = YES,
                    .crashedDuringExceptionHandling = recrash,
                };
            };

            beforeEach(^{
                AMAKSCrashLoaderTestsResetCallbackState();
            });

            it(@"Should not set KSCrash callback if callback is nil", ^{
                KSCrashConfiguration *capturedConfig = installWithCallback(NULL);

                [[theValue(capturedConfig.isWritingReportCallback == NULL) should] beYes];
            });

            it(@"Should set KSCrash callback if callback is provided", ^{
                KSCrashConfiguration *capturedConfig = installWithCallback(AMAKSCrashLoaderTestsClientCallback);

                [[theValue(capturedConfig.isWritingReportCallback != NULL) should] beYes];
            });

            it(@"Should write callback values into reserved user object", ^{
                KSCrashConfiguration *capturedConfig = installWithCallback(AMAKSCrashLoaderTestsClientCallback);
                KSCrashReportWriter writer = testWriter();
                KSCrash_ExceptionHandlingPlan plan = testPlan(NO);

                capturedConfig.isWritingReportCallback(&plan, &writer);

                [[theValue(g_AMAKSCrashLoaderTestsClientCallbackCalled) should] beYes];
                [[[NSString stringWithUTF8String:g_AMAKSCrashLoaderTestsBeginObjectName] should]
                    equal:kAMACrashContextCrashTimeErrorEnvironmentKey];
                [[[NSString stringWithUTF8String:g_AMAKSCrashLoaderTestsStringKey] should] equal:@"callback_key"];
                [[[NSString stringWithUTF8String:g_AMAKSCrashLoaderTestsStringValue] should] equal:@"callback_value"];
                [[theValue(g_AMAKSCrashLoaderTestsEndContainerCount) should] equal:theValue(1)];
            });

            it(@"Should ignore invalid callback values", ^{
                KSCrashConfiguration *capturedConfig = installWithCallback(AMAKSCrashLoaderTestsInvalidInputCallback);
                KSCrashReportWriter writer = testWriter();
                KSCrash_ExceptionHandlingPlan plan = testPlan(NO);

                capturedConfig.isWritingReportCallback(&plan, &writer);

                [[theValue(g_AMAKSCrashLoaderTestsClientCallbackCalled) should] beYes];
                [[theValue(g_AMAKSCrashLoaderTestsStringKey == NULL) should] beYes];
                [[theValue(g_AMAKSCrashLoaderTestsStringValue == NULL) should] beYes];
            });

            it(@"Should not call user callback for recrash", ^{
                KSCrashConfiguration *capturedConfig = installWithCallback(AMAKSCrashLoaderTestsClientCallback);
                KSCrashReportWriter writer = testWriter();
                KSCrash_ExceptionHandlingPlan plan = testPlan(YES);

                capturedConfig.isWritingReportCallback(&plan, &writer);

                [[theValue(g_AMAKSCrashLoaderTestsClientCallbackCalled) should] beNo];
                [[theValue(g_AMAKSCrashLoaderTestsBeginObjectName == NULL) should] beYes];
                [[theValue(g_AMAKSCrashLoaderTestsEndContainerCount) should] equal:theValue(0)];
            });
        });

        context(@"Crashed last launch", ^{
            context(@"Disabled", ^{
                it(@"Should not call KSCrash", ^{
                    [[ksCrash shouldNot] receive:@selector(previousTerminationReason)];
                    [crashLoader crashedLastLaunch];
                });
                it(@"Should return nil", ^{
                    [[crashLoader.crashedLastLaunch should] beNil];
                });
            });
            context(@"Enabled", ^{
                it(@"Should return YES for a recorded fatal crash", ^{
                    [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonCrash)];
                    [crashLoader enableCrashLoader];
                    [[crashLoader.crashedLastLaunch should] equal:@YES];
                });
                for (NSNumber *reason in @[@(KSTerminationReasonClean), @(KSTerminationReasonUnexplained),
                                           @(KSTerminationReasonMemoryLimit), @(KSTerminationReasonHang),
                                           @(KSTerminationReasonFirstLaunch)]) {
                    it([NSString stringWithFormat:@"Should return NO for non-crash termination %@", reason], ^{
                        [ksCrash stub:@selector(previousTerminationReason)
                            andReturn:theValue((KSTerminationReason)reason.integerValue)];
                        [crashLoader enableCrashLoader];
                        [[crashLoader.crashedLastLaunch should] equal:@NO];
                    });
                }
            });
        });

        context(@"Upgrade from KSCrash 2.5", ^{
            NSString *const legacyState = @"Data/CrashState.json";
            NSString *const legacyCrash = @"{\"version\":1,\"crashedLastLaunch\":true}";
            beforeEach(^{
                [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonFirstLaunch)];
            });

            it(@"Should consume the previous fatal crash once and suppress duplicate unhandled detection", ^{
                [[theValue(writeStoreFile(legacyState, legacyCrash)) should] beYes];
                [crashLoader enableCrashLoader];
                [[crashLoader.crashedLastLaunch should] equal:@YES];
                [[unhandledCrashDetector shouldNot] receive:@selector(checkUnhandledCrash:)];
                [crashLoader loadCrashReports];
                [[theValue(storeFileExists(legacyState)) should] beNo];

                AMAKSCrashLoader *next = [[AMAKSCrashLoader alloc] initWithUnhandledCrashDetector:unhandledCrashDetector
                                                                                      transactor:transactor];
                [next enableCrashLoader];
                [[next.crashedLastLaunch should] equal:@NO];
            });

            it(@"Should ignore a legacy crash after a clean termination", ^{
                [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonClean)];
                [[theValue(writeStoreFile(legacyState, legacyCrash)) should] beYes];
                [crashLoader enableCrashLoader];
                [[crashLoader.crashedLastLaunch should] equal:@NO];
                [[theValue(storeFileExists(legacyState)) should] beNo];
            });

            it(@"Should migrate a legacy crash on first launch after installation failed to complete", ^{
                [ksCrash stub:@selector(installWithConfiguration:error:) withBlock:^id(__unused NSArray *params) {
                    [[theValue(writeStoreFile(@"Data/last_run_id", [NSUUID UUID].UUIDString)) should] beYes];
                    return theValue(NO);
                }];
                [[theValue(writeStoreFile(legacyState, legacyCrash)) should] beYes];
                [crashLoader enableCrashLoader];
                [[crashLoader.crashedLastLaunch should] equal:@NO];
                [[theValue(storeFileExists(legacyState)) should] beYes];

                [ksCrash stub:@selector(installWithConfiguration:error:) andReturn:theValue(YES)];
                AMAKSCrashLoader *next = [[AMAKSCrashLoader alloc] initWithUnhandledCrashDetector:unhandledCrashDetector
                                                                                      transactor:transactor];
                [next enableCrashLoader];
                [[next.crashedLastLaunch should] equal:@YES];
                [[theValue(storeFileExists(legacyState)) should] beNo];
            });

            for (NSString *invalid in @[@"{", @"[]", @"{\"version\":2,\"crashedLastLaunch\":true}",
                                        @"{\"version\":true,\"crashedLastLaunch\":true}",
                                        @"{\"version\":1,\"crashedLastLaunch\":1}",
                                        @"{\"version\":1,\"crashedLastLaunch\":false}"]) {
                it([NSString stringWithFormat:@"Should ignore non-fatal or invalid legacy state: %@", invalid], ^{
                    [[theValue(writeStoreFile(legacyState, invalid)) should] beYes];
                    [crashLoader enableCrashLoader];
                    [[crashLoader.crashedLastLaunch should] equal:@NO];
                });
            }
        });

        context(@"Report store cleanup", ^{
            it(@"Should remove the entire crashes directory after installing required monitoring", ^{
                [crashLoader enableRequiredMonitoring];
                [[theValue(writeStoreFile(@"Reports/OldName-report-0000000000000017.json", @"{}")) should] beYes];
                [[theValue(writeStoreFile(@"Data/last_run_id", @"current")) should] beYes];
                [[reportStore shouldNot] receive:@selector(deleteAllReports)];

                [AMAKSCrashLoader purgeCrashesDirectory];

                [[theValue([[NSFileManager defaultManager] fileExistsAtPath:storePath]) should] beNo];
            });

            it(@"Should remove the crashes directory even when no report store is available", ^{
                [ksCrash stub:@selector(reportStore) andReturn:nil];
                [[theValue(writeStoreFile(@"Reports/old.json", @"{}")) should] beYes];

                [AMAKSCrashLoader purgeCrashesDirectory];

                [[theValue([[NSFileManager defaultManager] fileExistsAtPath:storePath]) should] beNo];
            });

            it(@"Should preserve sidecars if the store still has a pending report", ^{
                [crashLoader enableRequiredMonitoring];
                [reportStore stub:@selector(reportIDs) andReturn:@[]];
                [reportStore stub:@selector(reportCount) andReturn:theValue((NSInteger)1)];
                [[reportStore shouldNot] receive:@selector(cleanupOrphanedRunSidecars)];
                [crashLoader loadCrashReports];
            });

            it(@"Should not clean sidecars after a failed listing", ^{
                [crashLoader enableRequiredMonitoring];
                [reportStore stub:@selector(reportIDs) andReturn:nil];
                [[reportStore shouldNot] receive:@selector(cleanupOrphanedRunSidecars)];
                [crashLoader loadCrashReports];
            });

            it(@"Should clean orphaned runs even when a report under an old bundle name remains", ^{
                NSString *report = @"Reports/OldName-report-0000000000000017.json";
                [[theValue(writeStoreFile(report, @"{}")) should] beYes];
                [crashLoader enableRequiredMonitoring];
                [reportStore stub:@selector(reportIDs) andReturn:@[]];
                [[reportStore should] receive:@selector(cleanupOrphanedRunSidecars)];
                [crashLoader loadCrashReports];
                [[theValue(storeFileExists(report)) should] beYes];
            });
        });
        
        context(@"ANR reporting", ^{
            beforeEach(^{
                [crashLoader enableRequiredMonitoring];
            });
            
            afterEach(^{
                [AMAKSCrashReportDecoder clearStubs];
            });
            
            it(@"Should call KSCrash", ^{
                [[ksCrash should] receive:@selector(reportUserException:
                                                    reason:
                                                    language:
                                                    lineOfCode:
                                                    stackTrace:
                                                    logAllThreads:
                                                    terminateProgram:)];
                [crashLoader reportANR];
            });
            
            it(@"Should decode ANR crash report", ^{
                NSNumber *expectedCrashID = @123;
                [reportStore stub:@selector(reportIDs) andReturn:@[ expectedCrashID ]];
                AMAKSCrashReportDecoder *decoder = [AMAKSCrashReportDecoder nullMock];
                [AMAKSCrashReportDecoder stub:@selector(alloc) andReturn:decoder];
                [[decoder should] receive:@selector(initWithCrashID:) withArguments:expectedCrashID];
                
                [crashLoader reportANR];
                
                [AMAKSCrashReportDecoder clearStubs];
            });
            
            context(@"Should process decoded ANR", ^{
                __block AMADecodedCrash *crash = nil;
                AMAKSCrashReportDecoder __block *decoder;

                beforeEach(^{
                    crash = [AMADecodedCrash nullMock];
                    decoder = [AMAKSCrashReportDecoder nullMock];
                    [AMAKSCrashReportDecoder stub:@selector(alloc) andReturn:decoder];
                });

                it(@"Should send to delegate", ^{
                    [decoder stub:@selector(crashID) andReturn:crashID];
                    [[crashLoaderDelegate should] receive:@selector(crashLoader:didLoadANR:withError:)];
                    [(id<AMAKSCrashReportDecoderDelegate>)crashLoader crashReportDecoder:decoder
                                                                          didDecodeANR:crash
                                                                             withError:nil];
                });
                
                it(@"Should send to delegate if crashID is nil", ^{
                    [decoder stub:@selector(crashID) andReturn:nil];
                    [[crashLoaderDelegate should] receive:@selector(crashLoader:didLoadANR:withError:)];
                    [(id<AMAKSCrashReportDecoderDelegate>)crashLoader crashReportDecoder:decoder
                                                                          didDecodeANR:crash
                                                                             withError:nil];
                });
                
                it(@"Should purge crash report", ^{
                    [decoder stub:@selector(crashID) andReturn:crashID];
                    [[reportStore should] receive:@selector(deleteReportWithID:)
                                    withArguments:theValue(crashID.integerValue)];
                    [(id<AMAKSCrashReportDecoderDelegate>)crashLoader crashReportDecoder:decoder
                                                                          didDecodeANR:crash
                                                                             withError:nil];
                });
            });
        });
        
        context(@"Should detect unhandled crashes", ^{

            AMAUnhandledCrashCallback (^getUnhandledCrashCallback)(void) = ^{
                KWCaptureSpy *spy =
                    [unhandledCrashDetector captureArgument:@selector(checkUnhandledCrash:) atIndex:0];
                [crashLoader loadCrashReports];
                AMAUnhandledCrashCallback callback = spy.argument;
                return callback;
            };

            beforeEach(^{
                [reportStore stub:@selector(reportIDs) andReturn:@[]];
                [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonUnexplained)];
            });

            it(@"Should start detecting unhandled crashes on enable crash loading", ^{
                [[unhandledCrashDetector should] receive:@selector(startDetecting)];
                [crashLoader enableCrashLoader];
            });

            it(@"Should check unhandled crashes if not exists crashes for previous launch and probably "
                   "unhandled crash detecting enabled", ^{
                [crashLoader enableRequiredMonitoring];
                [[unhandledCrashDetector should] receive:@selector(checkUnhandledCrash:)];
                [crashLoader loadCrashReports];
            });

            it(@"Should not check unhandled crashes if exists crashes for previous launch", ^{
                [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonCrash)];
                [crashLoader enableRequiredMonitoring];
                [[unhandledCrashDetector shouldNot] receive:@selector(checkUnhandledCrash:)];
                [crashLoader loadCrashReports];
            });

            it(@"Should not check unhandled crashes if probably unhandled crash detecting is disabled", ^{
                crashLoader.isUnhandledCrashDetectingEnabled = NO;
                [[unhandledCrashDetector shouldNot] receive:@selector(checkUnhandledCrash:)];
                [crashLoader loadCrashReports];
            });

            it(@"Should dispatch unhandled crashes info to delegate", ^{
                [[crashLoaderDelegate should] receive:@selector(crashLoader:didDetectProbableUnhandledCrash:)];
                AMAUnhandledCrashCallback callback = getUnhandledCrashCallback();
                callback(AMAUnhandledCrashBackground);
            });

            context(@"Should dispatch to delegate unhandled crash type", ^{
                KWCaptureSpy __block *blockArgumentSpy;
                AMAUnhandledCrashCallback __block callback;

                beforeEach(^{
                    blockArgumentSpy =
                        [crashLoaderDelegate captureArgument:@selector(crashLoader:didDetectProbableUnhandledCrash:)
                                                     atIndex:1];
                    callback = getUnhandledCrashCallback();
                });

                it(@"If foreground", ^{
                    callback(AMAUnhandledCrashForeground);
                    [[blockArgumentSpy.argument should] equal:theValue(AMAUnhandledCrashForeground)];
                });

                it(@"If background", ^{
                    callback(AMAUnhandledCrashBackground);
                    [[blockArgumentSpy.argument should] equal:theValue(AMAUnhandledCrashBackground)];
                });

                it(@"If unknown", ^{
                    callback(AMAUnhandledCrashUnknown);
                    [[blockArgumentSpy.argument should] equal:theValue(AMAUnhandledCrashUnknown)];
                });
            });
        });
        context(@"Should process decoded crash", ^{
            __block AMADecodedCrash *crash = nil;
            AMAKSCrashReportDecoder __block *decoder;

            beforeEach(^{
                [crashLoader enableRequiredMonitoring];
                crash = [AMADecodedCrash nullMock];
                decoder = [AMAKSCrashReportDecoder nullMock];
                [AMAKSCrashReportDecoder stub:@selector(alloc) andReturn:decoder];
            });
            afterEach(^{
                [AMAKSCrashReportDecoder clearStubs];
            });

            it(@"Should send to delegate", ^{
                [decoder stub:@selector(crashID) andReturn:crashID];
                [[crashLoaderDelegate should] receive:@selector(crashLoader:didLoadCrash:withError:)];
                [(id<AMAKSCrashReportDecoderDelegate>)crashLoader crashReportDecoder:decoder
                                                                    didDecodeCrash:crash
                                                                         withError:nil];
            });

            it(@"Should send to delegate if crashID is nil", ^{
                [decoder stub:@selector(crashID) andReturn:nil];
                [[crashLoaderDelegate should] receive:@selector(crashLoader:didLoadCrash:withError:)];
                [(id<AMAKSCrashReportDecoderDelegate>)crashLoader crashReportDecoder:decoder
                                                                    didDecodeCrash:crash
                                                                         withError:nil];
            });

            it(@"Should purge crash report", ^{
                [decoder stub:@selector(crashID) andReturn:crashID];
                [[reportStore should] receive:@selector(deleteReportWithID:)
                                withArguments:theValue(crashID.integerValue)];
                [(id<AMAKSCrashReportDecoderDelegate>)crashLoader crashReportDecoder:decoder
                                                                    didDecodeCrash:crash
                                                                         withError:nil];
            });
        });

        context(@"Should handle crash if crash report not found", ^{
            __block AMATestAssertionHandler *handler = nil;

            beforeEach(^{
                handler = [AMATestAssertionHandler new];
                [handler beginAssertIgnoring];

                [ksCrash stub:@selector(previousTerminationReason) andReturn:theValue(KSTerminationReasonCrash)];
                [crashLoader enableRequiredMonitoring];
                [reportStore stub:@selector(deleteReportWithID:) withArguments:crashID];
                [reportStore stub:@selector(reportIDs) andReturn:@[ crashID ]];
                [reportStore stub:@selector(reportForID:) andReturn:nil];
            });

            afterEach(^{
                [handler endAssertIgnoring];
            });

            it(@"Should remove report decoder", ^{
                [crashLoader loadCrashReports];
                [[crashLoader.decoders should] beEmpty];
            });

            it(@"Should send to delegate", ^{
                [[crashLoaderDelegate should] receive:@selector(crashLoader:didLoadCrash:withError:)];
                [crashLoader loadCrashReports];
            });

            it(@"Should purge crash report", ^{
                [[reportStore should] receive:@selector(deleteReportWithID:)
                                withArguments:theValue(crashID.integerValue)];
                [crashLoader loadCrashReports];
            });
        });

        context(@"Crash safety", ^{

            __block dispatch_block_t transaction;
            __block AMACrashSafeTransactorRollbackBlock rollback;

            beforeEach(^{
                [crashLoader enableRequiredMonitoring];
                transaction = nil;
                rollback = nil;

                [transactor stub:@selector(processTransactionWithID:name:rollbackContext:transaction:rollback:)
                       withBlock:^id(NSArray *params) {
                    transaction = params[3];
                    rollback = params[4];

                    return nil;
                }];
                [transactor stub:@selector(processTransactionWithID:name:transaction:rollback:)
                       withBlock:^id(NSArray *params) {
                    transaction = params[2];
                    rollback = params[3];
                    
                    return nil;
                }];
            });

            context(@"Crash report IDs loading", ^{

                it(@"Should load crash IDs within transaction", ^{
                    [crashLoader loadCrashReports];
                    [[reportStore should] receive:@selector(reportIDs)];
                    transaction();
                });

                it(@"Should remove crashes within rollback", ^{
                    [[theValue(writeStoreFile(@"Data/last_run_id", @"current")) should] beYes];
                    [[reportStore shouldNot] receive:@selector(reportIDs)];
                    [[reportStore shouldNot] receive:@selector(cleanupOrphanedRunSidecars)];
                    [crashLoader loadCrashReports];
                    [[reportStore should] receive:@selector(deleteAllReports)];
                    rollback(@"context");
                    [[theValue(storeFileExists(@"Data/last_run_id")) should] beYes];
                });

                it(@"Should not call crash IDs loading outside of transaction", ^{
                    [[reportStore shouldNot] receive:@selector(reportIDs)];
                    [crashLoader loadCrashReports];
                });
            });

            context(@"Crash report loading", ^{

                NSArray *const reportIDs = @[ crashID ];

                it(@"Should remove last crash within rollback", ^{
                    [crashLoader handleCrashReports:reportIDs];
                    [[reportStore should] receive:@selector(deleteReportWithID:) withArguments:theValue(crashID.integerValue)];
                    rollback(@"context");
                });

                it(@"Should not call crash loading outside of transaction", ^{
                    [[reportStore shouldNot] receive:@selector(reportForID:)];
                    [crashLoader handleCrashReports:reportIDs];
                });
            });

            context(@"Crash report IDs loading", ^{
                NSArray *const reportIDs = @[ crashID ];
                
                it(@"Should receive report transaction name with report ID", ^{
                    NSString *const transactionName = [NSString stringWithFormat:@"ReportWithID_%lld", crashID.longLongValue];
                    
                    [[transactor should] receive:@selector(processTransactionWithID:name:transaction:rollback:)
                                   withArguments:kw_any(), transactionName, kw_any(), kw_any()];
                    
                    [crashLoader handleCrashReports:reportIDs];
                });
                
                it(@"Should receive decode transaction name with report ID", ^{
                    NSString *const transactionName = [NSString stringWithFormat:@"DecodeReport_%lld",
                                                       crashID.longLongValue];
                    
                    [[transactor should] receive:@selector(processTransactionWithID:name:rollbackContext:transaction:rollback:)
                                   withArguments:kw_any(), transactionName, kw_any(), kw_any(), kw_any()];
                    
                    [crashLoader handleCrashReports:reportIDs];
                });
            });
            
        });
    });
});

SPEC_END
