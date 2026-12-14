#import <AppMetricaLog/AppMetricaLog.h>
#import "AMASwiftLogImport.h"

@implementation AMALogConfigurator

- (void)setChannel:(AMALogChannel)channel enabled:(BOOL)enabled
{
    [AMASwiftLogBridge setChannel:channel verbose:enabled];
}

@end
