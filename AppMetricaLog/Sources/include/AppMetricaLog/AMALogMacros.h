
#import <AppMetricaLog/AppMetricaLog.h>

// These macros are for Objective-C call sites only. Swift code should use
// AppMetricaLogSwift.Logger directly; both APIs preserve the caller's file, function, and line.

#define AMALOG_MESSAGE(chn, lvl, btr, fmt, ...) \
        do { [[AMALogFacade sharedLog] logMessageToChannel:chn \
                                                     level:lvl \
                                                      file:__FILE__ \
                                                  function:__PRETTY_FUNCTION__ \
                                                      line:__LINE__ \
                                              addBacktrace:btr \
                                                    format:(fmt), ##__VA_ARGS__];\
        } while (0)

#define AMALogInfoChannel(channel, format, ...) AMALOG_MESSAGE(channel, AMALogLevelInfo, NO, format, ##__VA_ARGS__)
#define AMALogWarnChannel(channel, format, ...) AMALOG_MESSAGE(channel, AMALogLevelWarning, NO, format, ##__VA_ARGS__)
#define AMALogErrorChannel(channel, format, ...) AMALOG_MESSAGE(channel, AMALogLevelError, NO, format, ##__VA_ARGS__)
#define AMALogNotifyChannel(channel, format, ...) AMALOG_MESSAGE(channel, AMALogLevelNotify, NO, format, ##__VA_ARGS__)

// Reports an already detected failure; it is nonfatal unless a diagnostics handler is installed.
#define AMALogAssertChannel(channel, fmt, ...) \
    do { [[AMALogFacade sharedLog] reportAssertionFailureToChannel:(channel) \
                                                             file:__FILE__ \
                                                         function:__PRETTY_FUNCTION__ \
                                                             line:__LINE__ \
                                                           format:(fmt), ##__VA_ARGS__]; } while (0)
/**
 * Macros with predefined levels and implicit channel specification. To use this macro, define `AMA_LOG_CHANNEL` in submodule before importing AMALog.
 * The shared logger works without setup. The application can replace its outputs before SDK activation.
 */
#define AMALogInfo(format, ...) AMALogInfoChannel(AMA_LOG_CHANNEL, format, ##__VA_ARGS__)
#define AMALogWarn(format, ...) AMALogWarnChannel(AMA_LOG_CHANNEL, format, ##__VA_ARGS__)
#define AMALogError(format, ...) AMALogErrorChannel(AMA_LOG_CHANNEL, format, ##__VA_ARGS__)
#define AMALogNotify(format, ...) AMALogNotifyChannel(AMA_LOG_CHANNEL, format, ##__VA_ARGS__)
#define AMALogAssert(format, ...) AMALogAssertChannel(AMA_LOG_CHANNEL, format, ##__VA_ARGS__)

/**
 * Use AMALogLazy when preparing a log message requires expensive computations.
 * The block is not executed if the log level is disabled for the channel.
 *
 * Example:
 * AMALogLazy(AMALogLevelInfo, ^NSString *{
 *     return [self buildEventDescription:event];
 * });
 */
#define AMALogLazy(lvl, ...) \
    do { [[AMALogFacade sharedLog] logMessageToChannel:AMA_LOG_CHANNEL \
                                                level:(lvl) \
                                                 file:__FILE__ \
                                             function:__PRETTY_FUNCTION__ \
                                                 line:__LINE__ \
                                         addBacktrace:NO \
                                      messageProvider:(__VA_ARGS__)]; } while (0)

#if AMA_ALLOW_BACKTRACE_LOG
    #define AMALogBacktraceChannel(channel, format, ...) \
        AMALOG_MESSAGE(channel, AMALogLevelInfo, YES, format, ##__VA_ARGS__)
    #define AMALogBacktrace(format, ...) AMALogBacktraceChannel(AMA_LOG_CHANNEL, format, ##__VA_ARGS__)
#else /* AMA_ALLOW_BACKTRACE_LOG */
    #define AMALogBacktraceChannel(channel, format, ...)
    #define AMALogBacktrace(format, ...)
#endif /* AMA_ALLOW_BACKTRACE_LOG */
