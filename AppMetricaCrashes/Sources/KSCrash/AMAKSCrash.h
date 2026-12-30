
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface AMAKSCrash : NSObject

@property (class, readonly) NSString *crashesPath;

+ (BOOL)hasLegacyState;
+ (BOOL)hasLegacyCrash;
+ (void)removeLegacyState;

@end

NS_ASSUME_NONNULL_END
