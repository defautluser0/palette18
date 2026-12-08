#import <UIKit/UIKit.h>

@interface UISheetPresentationController (P18PrivateDeclarations)
@property (nonatomic, strong) UIView *sourceView;
- (void)_setShouldDismissWhenTappedOutside:(BOOL)dismiss;
- (void)_invalidateDetents;
@end

@protocol _UISheetPresentationControllerDetentResolutionContext <NSObject>
@property (nonatomic, readonly) CGRect _fullHeightPresentedViewFrame;
@end

@interface UISheetPresentationControllerDetent (P18LegacyDetents)
+ (instancetype)_detentWithIdentifier:(NSString *)identifier
               resolutionContextBlock:
                   (CGFloat (^)(id<_UISheetPresentationControllerDetentResolutionContext>))block;
@end

@interface UIButton (P18PrivateDeclarations)
+ (void)_setVisuallyHighlighted:(BOOL)highlighted
                       forViews:(NSArray<UIView *> *)views
                   initialPress:(BOOL)initialPress;
@end

@interface UISegmentedControl (P18PrivateDeclarations)
+ (CGFloat)_cornerRadiusForTraitCollection:(UITraitCollection *)traits size:(int)size;
+ (CGFloat)_sectionIndicatorInsetForTraitCollection:(UITraitCollection *)traits size:(int)size;
@end

@interface UIView (P18SpringAnimationDeclarations)
+ (void)_animateUsingSpringWithDampingRatio:(CGFloat)dampingRatio
                                   response:(CGFloat)response
                                   tracking:(BOOL)tracking
                      dampingRatioSmoothing:(CGFloat)dampingRatioSmoothing
                          responseSmoothing:(CGFloat)responseSmoothing
                            targetSmoothing:(CGFloat)targetSmoothing
                     projectionDeceleration:(CGFloat)projectionDeceleration
                                 animations:(void (^)(void))animations
                                 completion:(void (^)(BOOL finished))completion;
@end
