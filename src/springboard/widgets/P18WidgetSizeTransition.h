#import <Foundation/Foundation.h>

@class SBIconView;

NS_ASSUME_NONNULL_BEGIN

@interface P18WidgetSizeTransition : NSObject
+ (nullable instancetype)beginWithIconView:(SBIconView *)iconView;
+ (void)cancelForIconView:(SBIconView *)iconView;
- (void)applyAfterLayout;
- (void)finishGeometry:(BOOL)finished;
@end

NS_ASSUME_NONNULL_END
