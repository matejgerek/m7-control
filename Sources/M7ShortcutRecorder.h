#import <Cocoa/Cocoa.h>
#import "M7Config.h"

NS_ASSUME_NONNULL_BEGIN

@interface M7ShortcutRecorder : NSView

@property (nonatomic, strong, nullable) M7KeyCombo *combo;
@property (nonatomic, copy, nullable) void (^onComboChanged)(M7KeyCombo * _Nullable combo);

- (void)stopRecording;

@end

NS_ASSUME_NONNULL_END
