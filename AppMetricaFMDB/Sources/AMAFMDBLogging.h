#import <AppMetricaLog/AMALogFlags.h>

#ifdef AMA_LOG_CHANNEL
#undef AMA_LOG_CHANNEL
#endif

#define AMA_LOG_CHANNEL @"AppMetricaFMDB"

#import <AppMetricaLog/AppMetricaLog.h>
