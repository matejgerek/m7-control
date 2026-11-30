#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface M7SegmentedPill : NSView

@property (nonatomic, copy) NSArray<NSString *> *titles;
@property (nonatomic, assign) NSInteger selectedIndex; // -1 if none
@property (nonatomic, copy, nullable) void (^onSelectionChanged)(NSInteger index);

- (instancetype)initWithTitles:(NSArray<NSString *> *)titles;

@end

NS_ASSUME_NONNULL_END
