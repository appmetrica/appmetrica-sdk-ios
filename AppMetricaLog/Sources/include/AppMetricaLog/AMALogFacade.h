
#import <AppMetricaLog/AppMetricaLog.h>

NS_ASSUME_NONNULL_BEGIN

// Raw values match the Swift LogLevel passed across the module boundary.
typedef NS_ENUM(NSInteger, AMALogLevel) {
    AMALogLevelInfo    = 2,
    AMALogLevelNotify  = 3,
    AMALogLevelWarning = 4,
    AMALogLevelError   = 5,
} NS_SWIFT_NAME(LogLevel);

typedef BOOL (^AMALogFilterBlock)(NSString *channel, NSString *level) NS_SWIFT_SENDABLE;
typedef void (^AMALogWriterBlock)(NSDictionary<NSString *, id> *entry) NS_SWIFT_SENDABLE;

NS_SWIFT_NAME(LogFacade)
@interface AMALogFacade : NSObject

+ (instancetype)sharedLog;

/// Applies the main SDK activation preset below explicit app settings. Pass nil to restore module defaults.
+ (void)applyActivationLogsEnabled:(nullable NSNumber *)enabled
    NS_SWIFT_UNAVAILABLE("Use LogSystem.configure(scope:_:) instead.");

/// Sets a module's default levels: YES for development, NO for production. Neither mutes the channel.
+ (void)setChannel:(AMALogChannel)channel enabled:(BOOL)enabled
    NS_SWIFT_UNAVAILABLE("Use LogSystem.configure(scope:_:) instead.");

/// Configure the shared SDK logger before activation. The writer receives channel,
/// level, timestamp, message, metadata, file, function and line.
/// Each registration calls its filter and writer asynchronously on the same serial queue.
/// If the buffer is full, the new entry is dropped instead of blocking the caller.
+ (void)installOutputWithIdentifier:(NSString *)identifier
                   replacingOutputs:(BOOL)replace
                             filter:(AMALogFilterBlock)filter
                             writer:(AMALogWriterBlock)writer;
+ (void)removeOutputWithIdentifier:(NSString *)identifier;
+ (void)disableAllOutputs;

- (void)logMessageToChannel:(AMALogChannel)channel
                      level:(AMALogLevel)level
                       file:(const char *)file
                   function:(const char *)function
                       line:(NSUInteger)line
               addBacktrace:(BOOL)addBacktrace
                     format:(NSString *)format, ... NS_FORMAT_FUNCTION(7, 8);

- (void)logMessageToChannel:(AMALogChannel)channel
                      level:(AMALogLevel)level
                       file:(const char *)file
                   function:(const char *)function
                       line:(NSUInteger)line
               addBacktrace:(BOOL)addBacktrace
                    message:(NSString *)message;

/// Builds the message only when needed.
/// The block runs synchronously on the calling thread, at most once.
- (void)logMessageToChannel:(AMALogChannel)channel
                      level:(AMALogLevel)level
                       file:(const char *)file
                   function:(const char *)function
                       line:(NSUInteger)line
               addBacktrace:(BOOL)addBacktrace
            messageProvider:(NSString * (NS_NOESCAPE ^)(void))messageProvider
    NS_SWIFT_UNAVAILABLE("Use Logger instead.");

- (void)reportAssertionFailureToChannel:(AMALogChannel)channel
                                   file:(const char *)file
                               function:(const char *)function
                                   line:(NSUInteger)line
                                 format:(NSString *)format, ... NS_FORMAT_FUNCTION(5, 6);

@end

NS_ASSUME_NONNULL_END
