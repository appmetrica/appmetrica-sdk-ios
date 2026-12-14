
#import <AppMetricaLog/AppMetricaLog.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_NAME(LogConfigurator)
@interface AMALogConfigurator : NSObject

- (void)setChannel:(AMALogChannel)channel enabled:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END
