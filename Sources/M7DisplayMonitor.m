#import "M7DisplayMonitor.h"
#import <CoreGraphics/CoreGraphics.h>

// Samsung's EDID 3-letter PNP manufacturer ID ("SAM"):
// S=19 (10011), A=1 (00001), M=13 (01101) -> (19 << 10) | (1 << 5) | 13 = 0x4C2D.
static const uint32_t kSamsungEDIDVendorID = 0x4C2D;

@interface M7DisplayMonitor ()
@property (nonatomic, assign, readwrite) BOOL isMonitorConnected;
@property (nonatomic, strong, nullable) id screenObserver;
@property (nonatomic, strong, nullable) id wakeObserver;
@end

@implementation M7DisplayMonitor

- (instancetype)init {
    self = [super init];
    if (self) {
        _isMonitorConnected = [self checkConnected];
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (void)start {
    if (self.screenObserver) return;

    self.isMonitorConnected = [self checkConnected];

    __weak typeof(self) weakSelf = self;
    self.screenObserver = [[NSNotificationCenter defaultCenter]
        addObserverForName:NSApplicationDidChangeScreenParametersNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        [weakSelf reevaluate];
    }];

    self.wakeObserver = [[[NSWorkspace sharedWorkspace] notificationCenter]
        addObserverForName:NSWorkspaceDidWakeNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        [weakSelf reevaluate];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf reevaluate];
        });
    }];
}

- (void)stop {
    if (self.screenObserver) {
        [[NSNotificationCenter defaultCenter] removeObserver:self.screenObserver];
        self.screenObserver = nil;
    }
    if (self.wakeObserver) {
        [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self.wakeObserver];
        self.wakeObserver = nil;
    }
}

- (BOOL)checkConnected {
    for (NSScreen *screen in [NSScreen screens]) {
        NSNumber *screenNumber = screen.deviceDescription[@"NSScreenNumber"];
        if (![screenNumber isKindOfClass:[NSNumber class]]) continue;

        CGDirectDisplayID displayID = (CGDirectDisplayID)[screenNumber unsignedIntValue];
        if (CGDisplayIsBuiltin(displayID)) continue;

        if (CGDisplayVendorNumber(displayID) == kSamsungEDIDVendorID) {
            return YES;
        }

        // Fallback for AirPlay / virtual adapters that don't pass through the Samsung EDID vendor ID.
        NSString *name = screen.localizedName.lowercaseString;
        if (name.length > 0 &&
            ([name containsString:@"samsung"] || [name containsString:@"smart monitor"])) {
            return YES;
        }
    }
    return NO;
}

- (void)reevaluate {
    BOOL connected = [self checkConnected];
    if (connected != self.isMonitorConnected) {
        self.isMonitorConnected = connected;
        if (self.onConnectionChanged) {
            self.onConnectionChanged(connected);
        }
    }
}

@end
