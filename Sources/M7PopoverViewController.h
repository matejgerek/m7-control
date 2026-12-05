#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface M7PopoverViewController : NSViewController

@property (nonatomic, copy, nullable) void (^onPreferredSizeChanged)(NSSize size);
@property (nonatomic, copy, nullable) void (^onMenuBarIconVisibilityChanged)(BOOL visible);
@property (nonatomic, assign, readonly) NSInteger currentBacklight;
@property (nonatomic, assign, readonly) NSInteger currentVolume;
@property (nonatomic, assign, readonly) BOOL currentMuted;

- (void)refreshState;
- (void)nudgeBacklightBy:(NSInteger)delta showHUD:(BOOL)showHUD;
- (void)nudgeVolumeBy:(NSInteger)delta showHUD:(BOOL)showHUD;
- (void)toggleMuteShowHUD:(BOOL)showHUD;
- (void)setPresetBacklight:(NSInteger)backlight showHUD:(BOOL)showHUD;

@end

NS_ASSUME_NONNULL_END
