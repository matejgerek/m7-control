#import "M7HubStatus.h"
#import <ApplicationServices/ApplicationServices.h>

static NSString *const kM7HubStatusRequest = @"com.matejgerek.hub.status.request";

@implementation M7HubStatus

+ (void)start {
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(report)
                                                            name:kM7HubStatusRequest
                                                          object:nil
                                              suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [self report];
}

/// Writes ~/Library/Application Support/Hub/status/<bundle id>.json (schema hub-status/1).
/// Local Network is left out: macOS has no way to check it.
+ (void)report {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bundleID = [NSBundle mainBundle].bundleIdentifier;
    NSURL *support = [fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask].firstObject;
    NSURL *folder = [support URLByAppendingPathComponent:@"Hub/status" isDirectory:YES];
    BOOL isFolder = NO;
    if (!bundleID || ![fm fileExistsAtPath:folder.path isDirectory:&isFolder] || !isFolder) return;

    NSDictionary *status = @{
        @"schema": @"hub-status/1",
        @"id": bundleID,
        @"reported": [[[NSISO8601DateFormatter alloc] init] stringFromDate:[NSDate date]],
        @"permissions": @{@"accessibility": AXIsProcessTrusted() ? @"granted" : @"denied"},
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:status options:0 error:nil];
    NSString *name = [bundleID stringByAppendingPathExtension:@"json"];
    [data writeToURL:[folder URLByAppendingPathComponent:name] atomically:YES];
}

@end
