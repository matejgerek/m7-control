#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface M7MonitorState : NSObject
@property (nonatomic, assign) NSInteger backlight;      // 0..50
@property (nonatomic, assign) NSInteger volume;         // 0..100
@property (nonatomic, assign) BOOL muted;
@property (nonatomic, assign) BOOL powerOn;
@property (nonatomic, copy) NSString *inputSource;      // "USB-C", "HDMI1", "HDMI2"
@property (nonatomic, copy) NSString *pictureMode;
@property (nonatomic, copy) NSString *soundMode;
@end

@interface M7PictureState : NSObject
@property (nonatomic, assign) NSInteger contrast;       // 0..50
@property (nonatomic, assign) NSInteger color;          // 0..50
@property (nonatomic, assign) NSInteger sharpness;      // 0..20
@property (nonatomic, assign) NSInteger blackLevel;     // -5..5 (Samsung brightnessControl)
@end

/// Whether macOS lets the app reach devices on the local network. macOS has no way to ask,
/// so this is learned from what happens to connections to the monitor.
typedef NS_ENUM(NSInteger, M7LocalNetworkAccess) {
    M7LocalNetworkAccessUnknown = 0,
    M7LocalNetworkAccessGranted,
    M7LocalNetworkAccessDenied,
};

/// Posted on the main thread when `localNetworkAccess` changes.
extern NSNotificationName const M7ClientLocalNetworkAccessDidChangeNotification;

@interface M7Client : NSObject

+ (instancetype)shared;

/// Unknown until a connection to the monitor succeeds or macOS blocks one. Read on the main thread.
@property (nonatomic, readonly) M7LocalNetworkAccess localNetworkAccess;

- (void)fetchStateWithCompletion:(void (^)(M7MonitorState * _Nullable state, NSError * _Nullable error))completion;
- (void)fetchPictureStateWithCompletion:(void (^)(M7PictureState * _Nullable state, NSError * _Nullable error))completion;

- (void)setBacklight:(NSInteger)value completion:(nullable void (^)(NSInteger applied, NSError * _Nullable error))completion;
- (void)setVolume:(NSInteger)value completion:(nullable void (^)(NSInteger applied, NSError * _Nullable error))completion;
- (void)setMuted:(BOOL)muted completion:(nullable void (^)(BOOL applied, NSError * _Nullable error))completion;
- (void)setInputSource:(NSString *)source completion:(nullable void (^)(NSString * _Nullable applied, NSError * _Nullable error))completion;
- (void)setPower:(BOOL)on completion:(nullable void (^)(BOOL applied, NSError * _Nullable error))completion;

- (void)setContrast:(NSInteger)value completion:(nullable void (^)(NSError * _Nullable error))completion;
- (void)setColor:(NSInteger)value completion:(nullable void (^)(NSError * _Nullable error))completion;
- (void)setSharpness:(NSInteger)value completion:(nullable void (^)(NSError * _Nullable error))completion;
- (void)setBlackLevel:(NSInteger)value completion:(nullable void (^)(NSError * _Nullable error))completion;

- (void)pairWithIP:(NSString *)ip completion:(void (^)(NSString * _Nullable token, NSError * _Nullable error))completion;
- (void)discoverMonitorWithCompletion:(void (^)(NSString * _Nullable ip, NSString * _Nullable mac, NSString * _Nullable name))completion;
- (void)sendWakeOnLAN;

@end

NS_ASSUME_NONNULL_END
