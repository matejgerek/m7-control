#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Tells Hub (github.com/matejgerek/hub) which permissions M7 Control holds, so Hub can show
/// them. macOS answers that question only to the app itself. Does nothing on a Mac without Hub.
@interface M7HubStatus : NSObject

/// Reports now, and again each time Hub asks.
+ (void)start;

@end

NS_ASSUME_NONNULL_END
