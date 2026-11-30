#import <Cocoa/Cocoa.h>
#import "M7Config.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, M7HotKeyAction) {
    M7HotKeyActionBrightnessUp = 1,
    M7HotKeyActionBrightnessDown = 2,
    M7HotKeyActionVolumeUp = 3,
    M7HotKeyActionVolumeDown = 4,
    M7HotKeyActionMuteToggle = 5
};

@interface M7HotKeyManager : NSObject

@property (nonatomic, copy, nullable) void (^onAction)(M7HotKeyAction action);
@property (nonatomic, copy, nullable) void (^onTrustStateChanged)(BOOL trusted);

+ (instancetype)shared;

- (void)reloadAll;
- (void)setCustomHotKeysPaused:(BOOL)paused;

// Accessibility & Native Mac Media Keys
- (BOOL)isAccessibilityTrusted;
- (void)requestAccessibilityPrompt;
- (BOOL)isMediaTapActive;

// Formatting helpers
+ (UInt32)carbonModifiersFromEventFlags:(NSEventModifierFlags)flags;
+ (BOOL)isFunctionKeyCode:(UInt32)keyCode;
+ (NSString *)displayStringForCombo:(M7KeyCombo *)combo;

@end

NS_ASSUME_NONNULL_END
