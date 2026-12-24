
#import <Foundation/Foundation.h>

@class AMAFMDatabaseQueue;

@interface AMADatabaseQueueProvider : NSObject

- (AMAFMDatabaseQueue *)inMemoryQueue;
- (AMAFMDatabaseQueue *)queueForPath:(NSString *)path;

+ (instancetype)sharedInstance;

@end
