#import "M7HubStatus.h"
#import "M7Client.h"
#import <ApplicationServices/ApplicationServices.h>

static NSString *const kM7HubStatusRequest = @"com.matejgerek.hub.status.request";

@implementation M7HubStatus

+ (void)start {
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(report)
                                                            name:kM7HubStatusRequest
                                                          object:nil
                                              suspensionBehavior:NSNotificationSuspensionBehaviorDeliverImmediately];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(report)
                                                 name:M7ClientLocalNetworkAccessDidChangeNotification
                                               object:nil];
    [self report];
}

/// Writes ~/Library/Application Support/Hub/status/<bundle id>.json (schema hub-status/1).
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
        @"permissions": @{
            @"accessibility": AXIsProcessTrusted() ? @"granted" : @"denied",
            @"local-network": [self localNetworkState],
        },
    };
    NSData *data = [NSJSONSerialization dataWithJSONObject:status options:0 error:nil];
    NSString *name = [bundleID stringByAppendingPathExtension:@"json"];
    [data writeToURL:[folder URLByAppendingPathComponent:name] atomically:YES];
}

+ (NSString *)localNetworkState {
    switch ([M7Client shared].localNetworkAccess) {
        case M7LocalNetworkAccessGranted: return @"granted";
        case M7LocalNetworkAccessDenied: return @"denied";
        case M7LocalNetworkAccessUnknown: return @"unknown";
    }
}

@end
