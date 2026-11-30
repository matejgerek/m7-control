#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface M7ControlSlider : NSView

@property (nonatomic, assign) double minValue;
@property (nonatomic, assign) double maxValue;
@property (nonatomic, assign) double value;
@property (nonatomic, copy, nullable) NSString *symbolName;
@property (nonatomic, assign) BOOL dimmed;
@property (nonatomic, assign) BOOL compact;
@property (nonatomic, assign, readonly) BOOL isDragging;

@property (nonatomic, copy, nullable) void (^onValueChanged)(double value, BOOL isFinal);
@property (nonatomic, copy, nullable) void (^onIconClicked)(void);

- (instancetype)initWithMin:(double)min max:(double)max symbol:(nullable NSString *)symbol;

@end

NS_ASSUME_NONNULL_END
