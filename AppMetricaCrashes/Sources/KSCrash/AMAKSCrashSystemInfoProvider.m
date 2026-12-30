
#import "AMAKSCrashSystemInfoProvider.h"
#import "AMAKSCrashReportDecoder.h"
#import "AMAKSCrash.h"
#import "AMAKSCrashImports.h"
#import "AMASystemInfo.h"
#import <mach/mach.h>

@interface AMAKSCrashSystemInfoProvider ()

@property (nonatomic, strong, readonly) AMAKSCrashReportDecoder *decoder;

@end

@implementation AMAKSCrashSystemInfoProvider

- (instancetype)init
{
    return [self initWithDecoder:[[AMAKSCrashReportDecoder alloc] init]];
}

- (instancetype)initWithDecoder:(AMAKSCrashReportDecoder *)decoder
{
    self = [super init];
    if (self != nil) {
        _decoder = decoder;
    }
    return self;
}

- (AMASystemInfo *)currentSystemInfo
{
    NSDictionary *systemInfo = KSCrash.sharedInstance.systemInfo;
    // KSCrash 2.6 updates freeMemory and usableMemory only when collecting
    // event context. For manually reported errors these values may be zero or stale.
    if (systemInfo[kAMASysInfoMemorySize] != nil) {
        NSDictionary *memory = [self currentMemoryInfo];
        if (memory != nil) {
            NSMutableDictionary *updated = [systemInfo mutableCopy];
            [updated addEntriesFromDictionary:memory];
            systemInfo = updated;
        }
    }
    return [self.decoder systemInfoForDictionary:systemInfo];
}

- (NSDictionary *)currentMemoryInfo
{
    mach_port_t host = mach_host_self();
    vm_statistics_data_t stats = {};
    mach_msg_type_number_t count = HOST_VM_INFO_COUNT;
    kern_return_t result = host_statistics(host, HOST_VM_INFO, (host_info_t)&stats, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (result != KERN_SUCCESS) {
        return nil;
    }

    uint64_t pageSize = vm_kernel_page_size;
    uint64_t usablePages = (uint64_t)stats.active_count + stats.inactive_count + stats.wire_count + stats.free_count;
    return @{
        kAMASysInfoFreeMemory : @(pageSize * stats.free_count),
        kAMASysInfoUsableMemory : @(pageSize * usablePages),
    };
}

@end
