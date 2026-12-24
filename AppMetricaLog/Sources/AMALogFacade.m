#import <AppMetricaLog/AMALogFacade.h>
#import "AMASwiftLogImport.h"

@implementation AMALogFacade

+ (void)applyActivationLogsEnabled:(NSNumber *)enabled
{
    [AMASwiftLogBridge applyActivationLogsEnabled:enabled];
}

+ (void)setChannel:(AMALogChannel)channel enabled:(BOOL)enabled
{
    [AMASwiftLogBridge setChannel:channel verbose:enabled];
}

+ (void)installOutputWithIdentifier:(NSString *)identifier replacingOutputs:(BOOL)replace
                             filter:(AMALogFilterBlock)filter
                             writer:(AMALogWriterBlock)writer
{
    [AMASwiftLogBridge installOutput:identifier replace:replace filter:filter writer:writer];
}

+ (void)removeOutputWithIdentifier:(NSString *)identifier
{
    [AMASwiftLogBridge removeOutput:identifier];
}

+ (void)disableAllOutputs
{
    [AMASwiftLogBridge disableAllOutputs];
}

+ (instancetype)sharedLog
{
    static AMALogFacade *sharedLog = nil;
    static dispatch_once_t token;
    dispatch_once(&token, ^{
        sharedLog = [AMALogFacade new];
    });
    return sharedLog;
}

- (void)logMessageToChannel:(AMALogChannel)channel
                      level:(AMALogLevel)level
                       file:(const char *)file
                   function:(const char *)function
                       line:(NSUInteger)line
               addBacktrace:(BOOL)addBacktrace
                    message:(NSString *)message
{
    if (message == nil) {
        return;
    }
    [AMASwiftLogBridge writeChannel:channel level:level file:file function:function line:line
                          backtrace:addBacktrace message:^NSString *{ return message; }];
}

- (void)logMessageToChannel:(AMALogChannel)channel
                      level:(AMALogLevel)level
                       file:(const char *)file
                   function:(const char *)function
                       line:(NSUInteger)line
               addBacktrace:(BOOL)addBacktrace
                     format:(NSString *)format, ...
{
    if (format == nil) {
        return;
    }

    va_list args;
    va_start(args, format);
    // writeChannel evaluates this block synchronously or not at all. Capture a
    // pointer rather than an array (va_list is an array on x86_64).
    va_list *arguments = &args;
    [AMASwiftLogBridge writeChannel:channel level:level file:file function:function
                         line:line backtrace:addBacktrace message:^NSString *{
        return [[NSString alloc] initWithFormat:format arguments:*arguments];
    }];
    va_end(args);
}

- (void)logMessageToChannel:(AMALogChannel)channel
                      level:(AMALogLevel)level
                       file:(const char *)file
                   function:(const char *)function
                       line:(NSUInteger)line
               addBacktrace:(BOOL)addBacktrace
            messageProvider:(NSString * (NS_NOESCAPE ^)(void))messageProvider
{
    if (messageProvider == nil) {
        return;
    }
    [AMASwiftLogBridge writeChannel:channel level:level file:file function:function line:line
                          backtrace:addBacktrace message:messageProvider];
}

- (void)reportAssertionFailureToChannel:(AMALogChannel)channel
                                   file:(const char *)file
                               function:(const char *)function
                                   line:(NSUInteger)line
                                 format:(NSString *)format, ...
{
    if (format == nil) {
        return;
    }
    va_list args;
    va_start(args, format);
    va_list *arguments = &args;
    [AMASwiftLogBridge reportAssertionFailureToChannel:channel file:file function:function line:line
                                               message:^NSString *{
        return [[NSString alloc] initWithFormat:format arguments:*arguments];
    }];
    va_end(args);
}

@end
