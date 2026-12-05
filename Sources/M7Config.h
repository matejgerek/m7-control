#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const kM7ActionBrightnessUp;
extern NSString *const kM7ActionBrightnessDown;
extern NSString *const kM7ActionVolumeUp;
extern NSString *const kM7ActionVolumeDown;
extern NSString *const kM7ActionMute;

@interface M7KeyCombo : NSObject
@property (nonatomic, assign) UInt32 keyCode;
@property (nonatomic, assign) UInt32 carbonModifiers;
+ (instancetype)comboWithKeyCode:(UInt32)keyCode modifiers:(UInt32)carbonModifiers;
@end

@interface M7Config : NSObject

@property (nonatomic, copy) NSString *ip;
@property (nonatomic, copy, nullable) NSString *token;
@property (nonatomic, copy) NSString *mac;
@property (nonatomic, assign) BOOL macBrightnessKeysEnabled;
@property (nonatomic, assign) BOOL macVolumeKeysEnabled;
@property (nonatomic, assign) BOOL showMenuBarIcon;
@property (nonatomic, strong) NSMutableDictionary<NSString *, M7KeyCombo *> *customShortcuts;

+ (instancetype)shared;
- (void)load;
- (void)save;

- (nullable M7KeyCombo *)shortcutForAction:(NSString *)actionKey;
- (void)setShortcut:(nullable M7KeyCombo *)combo forAction:(NSString *)actionKey;

- (BOOL)isLaunchAtLoginEnabled;
- (BOOL)setLaunchAtLoginEnabled:(BOOL)enabled;

@end

NS_ASSUME_NONNULL_END
