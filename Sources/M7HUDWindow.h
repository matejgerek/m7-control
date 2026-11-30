#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface M7HUDWindow : NSObject

+ (instancetype)shared;
- (void)showWithSymbol:(NSString *)symbolName fraction:(double)fraction label:(NSString *)label dimmed:(BOOL)dimmed;

@end

NS_ASSUME_NONNULL_END
