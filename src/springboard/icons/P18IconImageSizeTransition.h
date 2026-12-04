#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@class SBIconView;

@interface P18IconImageSizeTransition : NSObject

// Capture before changing the provider, then apply once after final native layout.
// Both calls run on the main thread inside the 0.3-second size transition.
+ (nullable instancetype)beginWithIconView:(SBIconView *)iconView;
+ (void)cancelForImageView:(nullable UIView *)imageView;
- (void)applyAfterLayout;

@end

FOUNDATION_EXPORT void P18AnimateIconAccessoryPosition(UIView *accessoryView,
                                                       CGPoint startPosition);

NS_ASSUME_NONNULL_END
