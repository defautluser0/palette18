#import "P18IconLabelTransition.h"
#import "../../private/QuartzCore.h"

#import <math.h>
#import <objc/runtime.h>

static char P18LabelTransitionKey;
static NSString *const P18LabelAnimationKey = @"P18IconLabelTransition";

@interface P18IconLabelTransitionState : NSObject
@property (nonatomic) CGAffineTransform transform;
@property (nonatomic) CGFloat alpha;
@property (nonatomic) CGFloat blurRadius;
@property (nonatomic) CGFloat visibleAlpha;
@property (nonatomic) BOOL prepared;
@property (nonatomic) BOOL hiding;
@end

@implementation P18IconLabelTransitionState
@end

static CGFloat P18LabelBlurRadius(CALayer *layer, CGFloat fallback) {
    // Presentation filters can be missing or copied by Core Animation.
    @try {
        id radius = [layer.filters.firstObject valueForKey:@"inputRadius"];
        if ([radius isKindOfClass:NSNumber.class] && isfinite([radius doubleValue])) {
            return [radius doubleValue];
        }
    } @catch (__unused NSException *exception) {
    }
    return fallback;
}

static P18IconLabelTransitionState *P18CaptureLabelTransition(UIView *view) {
    P18IconLabelTransitionState *previous = objc_getAssociatedObject(view, &P18LabelTransitionKey);
    if (!previous || previous.prepared) {
        return previous;
    }
    P18IconLabelTransitionState *state = [P18IconLabelTransitionState new];
    CALayer *presentation = view.layer.presentationLayer;
    state.transform = presentation ? presentation.affineTransform : view.transform;
    state.alpha = presentation ? presentation.opacity : view.alpha;
    state.blurRadius = P18LabelBlurRadius(presentation, P18LabelBlurRadius(view.layer, 0.0));
    state.visibleAlpha = previous.visibleAlpha;
    state.prepared = YES;
    return state;
}

void P18PrepareIconLabelForReuse(UIView *view, BOOL animated) {
    if (!view) {
        return;
    }
    // Capture before native layout sees an identity transform. Replacing the
    // token first also makes the interrupted transaction's completion obsolete.
    P18IconLabelTransitionState *state = P18CaptureLabelTransition(view);
    objc_setAssociatedObject(view, &P18LabelTransitionKey, animated ? state : nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{
        [view.layer removeAnimationForKey:P18LabelAnimationKey];
        if (state) {
            view.layer.filters = nil;
            view.alpha = state.visibleAlpha;
        }
        view.hidden = YES;
        view.transform = CGAffineTransformIdentity;
    }];
}

void P18KeepAnimatingIconLabelVisible(UIView *view) {
    if (!view) {
        return;
    }
    P18IconLabelTransitionState *state = objc_getAssociatedObject(view, &P18LabelTransitionKey);
    if (state.hiding && !state.prepared) {
        view.hidden = NO;
    }
}

void P18AnimateIconLabel(UIView *view, BOOL appearing, void (^completion)(void)) {
    if (!view) {
        return;
    }
    P18IconLabelTransitionState *previous = P18CaptureLabelTransition(view);
    P18IconLabelTransitionState *state = [P18IconLabelTransitionState new];
    state.visibleAlpha = previous ? previous.visibleAlpha : view.alpha;
    state.hiding = !appearing;
    state.transform = previous ? previous.transform
                               : (appearing ? CGAffineTransformMakeScale(0.001, 0.001)
                                            : CGAffineTransformIdentity);
    state.alpha = previous ? previous.alpha : (appearing ? 0.0 : state.visibleAlpha);
    state.blurRadius = previous ? previous.blurRadius : (appearing ? 10.0 : 0.0);
    objc_setAssociatedObject(view, &P18LabelTransitionKey, state,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    CGAffineTransform targetTransform =
        appearing ? CGAffineTransformIdentity : CGAffineTransformMakeScale(0.001, 0.001);
    CGFloat targetAlpha = appearing ? state.visibleAlpha : 0.001;
    CGFloat targetRadius = appearing ? 0.0 : 10.0;
    CAFilter *filter = [CAFilter filterWithType:@"gaussianBlur"];
    [filter setValue:@"low" forKey:@"inputIntermediateBitDepth"];
    [filter setValue:@"low" forKey:@"inputQuality"];
    [filter setValue:@(targetRadius) forKey:@"inputRadius"];

    CABasicAnimation *scale = [CABasicAnimation animationWithKeyPath:@"transform"];
    scale.fromValue =
        [NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(state.transform)];
    scale.toValue =
        [NSValue valueWithCATransform3D:CATransform3DMakeAffineTransform(targetTransform)];
    CABasicAnimation *opacity = [CABasicAnimation animationWithKeyPath:@"opacity"];
    opacity.fromValue = @(state.alpha);
    opacity.toValue = @(targetAlpha);
    CABasicAnimation *blur =
        [CABasicAnimation animationWithKeyPath:@"filters.gaussianBlur.inputRadius"];
    blur.fromValue = @(state.blurRadius);
    blur.toValue = @(targetRadius);
    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[scale, opacity, blur];
    group.duration = 0.3;
    group.fillMode = kCAFillModeForwards;
    group.removedOnCompletion = NO;
    for (CAAnimation *animation in group.animations) {
        animation.duration = group.duration;
        animation.fillMode = kCAFillModeForwards;
    }
    group.timingFunction =
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];

    // One explicitly owned, non-additive group avoids compounding UIKit's
    // relative transform animations when native layout resets a reused label.
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [CATransaction setCompletionBlock:^{
            if (objc_getAssociatedObject(view, &P18LabelTransitionKey) != state) {
                return;
            }
            objc_setAssociatedObject(view, &P18LabelTransitionKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [UIView performWithoutAnimation:^{
                view.layer.filters = nil;
                if (completion) {
                    completion();
                }
                if (!appearing && (view.hidden || !view.superview)) {
                    view.transform = CGAffineTransformIdentity;
                    view.alpha = state.visibleAlpha;
                }
                [view.layer removeAnimationForKey:P18LabelAnimationKey];
            }];
        }];
        [view.layer removeAnimationForKey:P18LabelAnimationKey];
        view.hidden = NO;
        // Native layout may run again during the transition. Keep its model
        // geometry unscaled; the explicit animation owns the shrinking image.
        view.transform = CGAffineTransformIdentity;
        view.alpha = state.visibleAlpha;
        view.layer.filters = @[filter];
        [view.layer addAnimation:group forKey:P18LabelAnimationKey];
        [CATransaction commit];
    }];
}
