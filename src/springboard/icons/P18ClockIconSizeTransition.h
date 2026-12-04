#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface P18ClockIconSizeTransition : NSObject
+ (void)cancelForImageView:(nullable UIView *)imageView;

// Main-thread lifecycle: begin before changing image info, updateMetrics after
// applying it, then finish when the icon size animation completes.
+ (nullable instancetype)beginWithImageView:(nullable UIView *)imageView animated:(BOOL)animated;
- (void)updateMetrics;
- (void)finish;

@end

NS_ASSUME_NONNULL_END
