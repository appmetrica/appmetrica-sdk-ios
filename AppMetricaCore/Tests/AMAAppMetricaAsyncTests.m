
#import <AppMetricaCoreExtension/AppMetricaCoreExtension.h>
#import <AppMetricaCoreUtils/AppMetricaCoreUtils.h>
#import <AppMetricaKiwi/AppMetricaKiwi.h>
#import <AppMetricaLog/AppMetricaLog.h>
#import <AppMetricaWebKit/AppMetricaWebKit.h>
#import <AppMetricaTestUtils/AppMetricaTestUtils.h>
#import <AppMetricaPlatform/AppMetricaPlatform.h>
#import "AMAAppMetricaImpl+TestUtilities.h"
#import "AMAAdRevenueInfo.h"
#import "AMAAdServicesReportingController.h"
#import "AMAAppMetrica+Internal.h"
#import "AMAAppMetrica+TestUtilities.h"
#import "AMAAppMetrica.h"
#import "AMAAppMetricaImplTestFactory.h"
#import "AMAAppMetricaPreloadInfo+AMAInternal.h"
#import "AMAAppMetricaPreloadInfo.h"
#import "AMAAppOpenWatcher.h"
#import "AMAAttributionController.h"
#import "AMAAutoPurchasesWatcher.h"
#import "AMACachingStorageProvider.h"
#import "AMADeepLinkProcessor.h"
#import "AMADispatchStrategiesContainer.h"
#import "AMADispatchStrategy+Private.h"
#import "AMADispatchStrategyMask.h"
#import "AMADispatcher.h"
#import "AMADispatchingController.h"
#import "AMAECommerce.h"
#import "AMAEnvironmentContainer.h"
#import "AMAEvent.h"
#import "AMAEventBuilder.h"
#import "AMAEventCountDispatchStrategy.h"
#import "AMAEventPollingDelegateMock.h"
#import "AMAEventStorage+TestUtilities.h"
#import "AMAExtensionsReportController.h"
#import "AMAExtrasContainer.h"
#import "AMAExternalAttributionController.h"
#import "AMAInternalEventsReporter.h"
#import "AMALocationManager.h"
#import "AMAMetricaConfigurationTestUtilities.h"
#import "AMAPermissionsController.h"
#import "AMAProfileAttribute.h"
#import "AMAReporter.h"
#import "AMAReporterConfiguration.h"
#import "AMAReporterStateStorage.h"
#import "AMAReporterStorage.h"
#import "AMAReporterStoragesContainer.h"
#import "AMAReporterTestHelper.h"
#import "AMARevenueInfo.h"
#import "AMASessionStorage.h"
#import "AMAStartupController.h"
#import "AMAStartupItemsChangedNotifier.h"
#import "AMAStartupStorageProvider.h"
#import "AMAStringEventValue.h"
#import "AMATimerDispatchStrategy.h"
#import "AMAUserProfile.h"
#import "AMAAppMetricaConfigurationManager.h"
#import "AMAFirstActivationDetector.h"
#import "AMAMetricaPersistentConfiguration.h"
#import <AppMetricaTestUtils/AppMetricaTestUtils.h>
#import "AMAAppMetricaConfiguration+JSONSerializable.h"
#import "AMAAnonymousActivationPolicy.h"
#import "AMADataSendingRestrictionController.h"
#import "AMAReporterAutocollectedDataProvider.h"
#import "AMAAppMetricaMock.h"
#import "AMASavedAppMetricaConfigRepository.h"

static NSString *apiKey = @"550e8400-e29b-41d4-a716-446655440000";
static NSString *const anonymousApiKey = @"629a824d-c717-4ba5-bc0f-3f3968554d01";


@interface AMAAppMetricaActivationTestCase : XCTestCase

@property (nonatomic, strong) AMAAppMetricaConfiguration *configuration;
@property (nonatomic, strong) AMAReporterTestHelper *reporterTestHelper;
@property (nonatomic, strong) AMAEventStorage *eventStorage;
@property (nonatomic, strong) AMAEventStorage *anomymousEventStorage;
@property (nonatomic, strong) AMAAppMetricaImpl *appMetricaImpl;
@property (nonatomic, strong) AMAStubHostAppStateProvider *hostStateProvider;
@property (nonatomic, strong) AMAStartupController *startupController;
@property (nonatomic, strong) AMAPermissionsController *permissionsController;
@property (nonatomic, strong) AMAExtensionsReportController *extensionsReportController;
@property (nonatomic, strong) AMADispatchStrategiesContainer *dispatchStrategiesContainer;
@property (nonatomic, strong) AMAAppOpenWatcher *appOpenWatcher;
@property (nonatomic, strong) AMAAdServicesReportingController *adServicesReportingController;
@property (nonatomic, strong) AMAAutoPurchasesWatcher *autoPurchasesWatcher;
@property (nonatomic, strong) AMADispatchingController *dispatchingController;
@property (nonatomic, strong) AMADeepLinkProcessor *deepLinkProcessor;
@property (nonatomic, strong) AMAInternalEventsReporter *internalEventsReporter;
@property (nonatomic, strong) AMAStartupItemsChangedNotifier *startupNotifier;
@property (nonatomic, strong) AMAExternalAttributionController *externalAttributionController;
@property (nonatomic, strong) AMAFirstActivationDetector *firstActivationDetector;
@property (nonatomic, strong) AMADataSendingRestrictionController *restrictionController;
@property (nonatomic, strong) AMAReporterAutocollectedDataProvider *autocollectedDataProvider;
@property (nonatomic, strong) AMAManualCurrentQueueExecutor *executor;
@property (nonatomic, strong) AMAMetricaConfiguration *metricaConfiguration;

@end

@implementation AMAAppMetricaActivationTestCase

- (void)setUp
{
    [AMALocationManager stub:@selector(sharedManager)];
    self.configuration = [AMAAppMetricaConfiguration nullMock];
    [self.configuration stub:@selector(APIKey) andReturn:apiKey];
    self.startupController = [AMAStartupController stubbedNullMockForInit:
        @selector(initWithTimeoutRequestsController:attributionController:stateProvider:)];
    self.permissionsController = [AMAPermissionsController stubbedNullMockForInit:@selector(initWithConfiguration:
                                                                                       extrcator:
                                                                                       dateProvider:)];
    self.extensionsReportController = [AMAExtensionsReportController stubbedNullMockForInit:@selector(initWithReporter:
                                                                                                 conditionProvider:
                                                                                                 provider:
                                                                                                 executor:)];
    self.dispatchStrategiesContainer = [AMADispatchStrategiesContainer stubbedNullMockForDefaultInit];
    
    self.appOpenWatcher = [AMAAppOpenWatcher stubbedNullMockForDefaultInit];
    self.autoPurchasesWatcher = [AMAAutoPurchasesWatcher stubbedNullMockForInit:@selector(initWithExecutor:)];
    self.deepLinkProcessor = [AMADeepLinkProcessor stubbedNullMockForDefaultInit];
    self.adServicesReportingController = [AMAAdServicesReportingController stubbedNullMockForInit:@selector(initWithApiKey:
                                                                                                       reporterStateStorage:)];
    self.dispatchingController = [AMADispatchingController stubbedNullMockForInit:@selector(initWithTimeoutConfiguration:)];
    self.internalEventsReporter = [AMAInternalEventsReporter nullMock];
    self.firstActivationDetector = [AMAFirstActivationDetector stubbedNullMockForDefaultInit];
    
    self.autocollectedDataProvider = [AMAReporterAutocollectedDataProvider stubbedNullMockForInit:@selector(initWithPersistentConfiguration:)];

    self.hostStateProvider = [AMAStubHostAppStateProvider new];
    self.hostStateProvider.hostState = AMAHostAppStateBackground;

    [AMAMetricaConfigurationTestUtilities stubConfigurationWithAppVersion:@"1.00"
                                                              buildNumber:100];
    self.metricaConfiguration = [AMAMetricaConfiguration sharedInstance];
    
    self.reporterTestHelper = [[AMAReporterTestHelper alloc] init];
    self.eventStorage = [self.reporterTestHelper appReporterForApiKey:apiKey].reporterStorage.eventStorage;
    self.anomymousEventStorage = [self.reporterTestHelper appReporterForApiKey:anonymousApiKey].reporterStorage.eventStorage;
    self.startupNotifier = [AMAStartupItemsChangedNotifier stubbedNullMockForDefaultInit];
    self.externalAttributionController = [AMAExternalAttributionController stubbedNullMockForInit:@selector(initWithReporter:)];
    
    self.executor = [AMAManualCurrentQueueExecutor new];
    
    self.appMetricaImpl = [[AMAAppMetricaImplStub alloc] initWithHostStateProvider:self.hostStateProvider
                                                                          executor:self.executor
                                                                reporterTestHelper:self.reporterTestHelper];
    [AMAAppMetrica stub:@selector(sharedImpl) andReturn:self.appMetricaImpl];
    
    id<AMAAsyncExecuting, AMASyncExecuting> executor = [AMACurrentQueueExecutor new];
    [AMAAppMetrica stub:@selector(sharedExecutor) andReturn:executor];
    [AMAAppMetrica stub:@selector(sharedInternalEventsReporter) andReturn:self.internalEventsReporter];
    
    self.restrictionController = [AMADataSendingRestrictionController stubbedNullMockForDefaultInit];
    [AMADataSendingRestrictionController stub:@selector(sharedInstance) andReturn:self.restrictionController];
    
    // syncExecute not be called
    AMAAppMetricaMock.sharedExecutor = executor;
    AMAAppMetricaMock.sharedImpl = self.appMetricaImpl;
    AMAAppMetricaMock.metricaConfiguration = self.metricaConfiguration;
}

- (void)tearDown
{
    [AMAAppMetricaMock resetSharedDependencies];
    [AMAReporterStoragesContainer clearStubs];
    [AMAExternalAttributionController clearStubs];
    [AMAReporterAutocollectedDataProvider clearStubs];
    [AMAAdServicesReportingController clearStubs];
    [AMADeepLinkProcessor clearStubs];
    [AMAAutoPurchasesWatcher clearStubs];
    [AMAPermissionsController clearStubs];
    [AMAStartupController clearStubs];
    [AMAStartupItemsChangedNotifier clearStubs];
    [AMAFirstActivationDetector clearStubs];
    [AMAAppOpenWatcher clearStubs];
    [AMADispatchStrategiesContainer clearStubs];
    [AMADataSendingRestrictionController clearStubs];
    [AMAMetricaConfigurationTestUtilities destubConfiguration];
    [AMALocationManager clearStubs];
    [AMAAppMetrica clearStubs];
    [AMAMetricaConfiguration clearStubs];
    [[AMAMetricaConfiguration sharedInstance] clearStubs];
    [AMAReporterStoragesContainer clearStubs];
    [self.reporterTestHelper destub];
    self.appMetricaImpl = nil;
}

@end

@interface AMAAppMetricaAsyncTests : AMAAppMetricaActivationTestCase
@end

@implementation AMAAppMetricaAsyncTests

- (void)testEventImmediatelyAfterSynchronousActivationIsAccepted
{
    AMAAppMetricaConfiguration *config = [[AMAAppMetricaConfiguration alloc] initWithAPIKey:apiKey];

    [AMAAppMetricaMock activateWithConfiguration:config];

    XCTAssertTrue([AMAAppMetricaMock isActivatedAsMain]);
    XCTAssertNotNil(self.appMetricaImpl.mainReporter);
    
    XCTestExpectation *failureExpectation = [self expectationWithDescription:@"should not be called"];
    failureExpectation.inverted = YES;
    
    [AMAAppMetricaMock reportEvent:@"test" onFailure:^(NSError * _Nonnull error) {
        [failureExpectation fulfill];
    }];

    [self.executor execute];

    [self waitForExpectations:@[ failureExpectation ] timeout:1];
}

@end

@interface AMAAppMetricaLoggingTests : AMAAppMetricaActivationTestCase
@property (nonatomic, copy) NSString *additionalKey;
@end

@implementation AMAAppMetricaLoggingTests

- (void)setUp
{
    [super setUp];
    self.additionalKey = NSUUID.UUID.UUIDString;
    // The test injects sharedImpl instead of going through the SDK singleton initializer.
    [self.metricaConfiguration.inMemory markAppMetricaImplCreated];
    [AMALogFacade applyActivationLogsEnabled:nil];
}

- (void)tearDown
{
    [AMALogFacade applyActivationLogsEnabled:nil];
    [super tearDown];
}

- (NSArray<NSString *> *)receivedLevelsForKeys:(NSArray<NSString *> *)keys
{
    NSString *marker = NSUUID.UUID.UUIDString;
    NSMutableArray<NSString *> *levels = [NSMutableArray array];
    XCTestExpectation *finished = [self expectationWithDescription:@"Core output drained"];
    [AMALogFacade installOutputWithIdentifier:marker replacingOutputs:NO
                                      filter:^BOOL(NSString *channel, NSString *level) {
        return [channel isEqualToString:@"AppMetricaCore"];
    } writer:^(NSDictionary *record) {
        NSString *message = record[@"message"];
        if ([message isEqualToString:marker]) {
            [finished fulfill];
        }
        else if ([message hasPrefix:@"Client event is received:"] && [message containsString:marker]) {
            [levels addObject:record[@"level"]];
        }
    }];
    @try {
        NSUInteger index = 0;
        for (NSString *key in keys) {
            id<AMAAppMetricaReporting> reporter = [AMAAppMetricaMock reporterForAPIKey:key];
            XCTAssertNotNil(reporter);
            [reporter reportEvent:[marker stringByAppendingFormat:@"-%lu", (unsigned long)index++] onFailure:nil];
        }
        // The output queue is serial, so this marker follows all received-event diagnostics.
        AMALogErrorChannel(@"AppMetricaCore", @"%@", marker);
        [self waitForExpectations:@[finished] timeout:5];
        return [levels copy];
    } @finally {
        [AMALogFacade removeOutputWithIdentifier:marker];
    }
}

- (void)activateMainWithLogs:(BOOL)mainLogs additionalReporterWithLogs:(BOOL)reporterLogs
{
    AMAAppMetricaConfiguration *main = [[AMAAppMetricaConfiguration alloc] initWithAPIKey:apiKey];
    main.logsEnabled = mainLogs;
    [AMAAppMetricaMock activateWithConfiguration:main];
    AMAMutableReporterConfiguration *additional =
        [[AMAMutableReporterConfiguration alloc] initWithAPIKey:self.additionalKey];
    additional.logsEnabled = reporterLogs;
    [AMAAppMetricaMock activateReporterWithConfiguration:additional];
}

- (void)testMainReporterPromotesOnlyItsOwnEventsInDevelopment
{
    [self activateMainWithLogs:YES additionalReporterWithLogs:NO];
    NSArray *levels = [self receivedLevelsForKeys:@[apiKey, self.additionalKey]];
    XCTAssertEqualObjects(levels, (@[@"notice", @"info"]));
}

- (void)testAdditionalReporterCanPromoteItsOwnEventsInProduction
{
    [self activateMainWithLogs:NO additionalReporterWithLogs:YES];
    XCTAssertEqualObjects([self receivedLevelsForKeys:@[apiKey]], @[]);
    XCTAssertEqualObjects([self receivedLevelsForKeys:@[self.additionalKey]], @[@"notice"]);
}

- (void)testRestoredProductionPresetSurvivesRejectedActivationUntilAnotherKeyActivates
{
    AMAAppMetricaConfiguration *saved = [[AMAAppMetricaConfiguration alloc] initWithAPIKey:apiKey];
    saved.logsEnabled = NO;
    AMASavedAppMetricaConfigRepository *repository = [[AMASavedAppMetricaConfigRepository alloc]
        initWithPersistentConfiguration:self.metricaConfiguration.persistent];
    [repository saveConfiguration:[[AMAAppMetricaConfiguration alloc] initWithJSON:saved.JSON] refreshTTL:YES];

    // Without an explicit NO the module's info messages would be visible.
    [AMALogFacade setChannel:@"AppMetricaCore" enabled:YES];
    @try {
        [AMAAppMetricaMock activate];
        XCTAssertTrue([AMAAppMetricaMock isReporterCreatedForAPIKey:apiKey]);
        XCTAssertEqualObjects([self receivedLevelsForKeys:@[apiKey]], @[]);

        AMAAppMetricaConfiguration *same = [[AMAAppMetricaConfiguration alloc] initWithAPIKey:apiKey];
        same.logsEnabled = YES;
        [AMAAppMetricaMock activateWithConfiguration:same];
        XCTAssertFalse([AMAAppMetricaMock isActivatedAsMain]);
        XCTAssertEqualObjects([self receivedLevelsForKeys:@[apiKey]], @[]);
    } @finally {
        [AMALogFacade setChannel:@"AppMetricaCore" enabled:NO];
    }

    AMAAppMetricaConfiguration *next = [[AMAAppMetricaConfiguration alloc] initWithAPIKey:self.additionalKey];
    next.logsEnabled = YES;
    [AMAAppMetricaMock activateWithConfiguration:next];
    XCTAssertTrue([AMAAppMetricaMock isActivatedAsMain]);
    // A fresh reporter logs at info, which only the new activation allows.
    NSArray *levels = [self receivedLevelsForKeys:@[self.additionalKey, NSUUID.UUID.UUIDString]];
    XCTAssertEqualObjects(levels, (@[@"notice", @"info"]));
}

@end
