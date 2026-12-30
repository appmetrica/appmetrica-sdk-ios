
#import "AMAKSCrash.h"
#import <AppMetricaCoreUtils/AppMetricaCoreUtils.h>
#import <AppMetricaStorageUtils/AppMetricaStorageUtils.h>
#import <AppMetricaPlatform/AppMetricaPlatform.h>

static NSString *const kAMAAppMetricaCrashReportsDirectoryNamePostfix = @".CrashReports";

@implementation AMAKSCrash

+ (NSString *)crashesPath
{
    static NSString *path = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray *cachePaths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *cachePath = [cachePaths firstObject];
        NSString *bundleName = [AMAPlatformDescription SDKBundleName];
        NSString *directoryName = [bundleName stringByAppendingString:kAMAAppMetricaCrashReportsDirectoryNamePostfix];
        path = [cachePath stringByAppendingPathComponent:directoryName];
    });
    return path;
}

+ (NSString *)legacyStatePath
{
    return [self.crashesPath stringByAppendingPathComponent:@"Data/CrashState.json"];
}

+ (BOOL)hasLegacyState
{
    return [[NSFileManager defaultManager] fileExistsAtPath:self.legacyStatePath];
}

+ (BOOL)hasLegacyCrash
{
    NSData *data = [NSData dataWithContentsOfFile:self.legacyStatePath];
    NSDictionary *state = [AMAJSONSerialization dictionaryWithJSONData:data error:NULL];

    // Ensure version is a number and crashedLastLaunch is a boolean, since @1 equals @YES.
    id jsonTrue = (__bridge id)kCFBooleanTrue;
    id version = state[@"version"];
    BOOL isSupportedVersion = [version isEqual:@1] && version != jsonTrue;

    return isSupportedVersion && state[@"crashedLastLaunch"] == jsonTrue;
}

+ (void)removeLegacyState
{
    [AMAFileUtility deleteFileAtPath:self.legacyStatePath];
}

@end
