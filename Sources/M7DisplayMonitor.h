#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

/// Watches macOS displays and reports whether a Samsung monitor is currently
/// connected to this Mac (via USB-C, HDMI, or AirPlay).
@interface M7DisplayMonitor : NSObject

@property (nonatomic, assign, readonly) BOOL isMonitorConnected;
@property (nonatomic, copy, nullable) void (^onConnectionChanged)(BOOL connected);

- (void)start;
- (void)stop;
- (BOOL)checkConnected;

@end

NS_ASSUME_NONNULL_END
