
#import <AppMetricaPlatform/AppMetricaPlatform.h>
#import "AMACore.h"
#import <sqlite3.h>
#import <AppMetricaFMDB/AppMetricaFMDB.h>
#import "AMADatabaseQueueProvider.h"

@implementation AMADatabaseQueueProvider

- (NSString *)addNolockFlag:(NSString *)path
{
    return [NSString stringWithFormat:@"file:%@?nolock=1", path];
}

- (AMAFMDatabaseQueue *)inMemoryQueue
{
    return [[AMAFMDatabaseQueue alloc] initWithPath:nil];
}

- (AMAFMDatabaseQueue *)queueForPath:(NSString *)path
{
    [AMAFileUtility createPathIfNeeded:[path stringByDeletingLastPathComponent]];
    AMALogInfo(@"Database path: %@", path);

    [AMAFileUtility removeFileProtectionForPath:path];

    NSString *databaseOpenPath = [AMAPlatformDescription isExtension] ? [self addNolockFlag:path] : path;
    AMAFMDatabaseQueue *dbQueue = [[AMAFMDatabaseQueue alloc] initWithPath:databaseOpenPath
                                                                     flags:(SQLITE_OPEN_READWRITE |
                                                                            SQLITE_OPEN_CREATE |
                                                                            SQLITE_OPEN_FILEPROTECTION_NONE)];
    if ([AMAFileUtility setSkipBackupAttributesOnPath:path] == NO) {
        AMALogWarn(@"Failed to set the skip-backup attribute");
    }

    return dbQueue;
}

+ (instancetype)sharedInstance
{
    static AMADatabaseQueueProvider *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[AMADatabaseQueueProvider alloc] init];
    });
    return instance;
}


@end
