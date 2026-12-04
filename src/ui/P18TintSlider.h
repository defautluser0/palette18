#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// A Home Screen tint slider. Dragging retains the initial thumb-to-finger offset.
@interface P18TintSlider : UIControl
@property (nonatomic) CGFloat value;
@property (nonatomic, readonly) UIGestureRecognizer *sliderGestureRecognizer;
@property (nonatomic, copy) NSArray<UIColor *> *gradientColors;
@property (nonatomic, strong) UIColor *thumbColor;
- (instancetype)initWithAccessibilityLabel:(NSString *)label;
@end

NS_ASSUME_NONNULL_END
