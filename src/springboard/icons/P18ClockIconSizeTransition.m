#import "P18ClockIconSizeTransition.h"

#import "../../private/LiveIcons.h"
#import "../../private/SpringBoardHome.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
#include <stdlib.h>

static char P18ClockIconSizeTransitionKey;
static NSString *const P18ClockHandFadeKey = @"P18ClockIconSizeTransitionOpacity";
enum { P18ClockMetricsBufferSize = 512 };

static void P18PerformWithoutLayerActions(void (^actions)(void)) {
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        actions();
        [CATransaction commit];
    }];
}

static NSArray<NSString *> *P18ClockLayerIvarNames(void) {
    static NSArray<NSString *> *names;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        names = @[@"_seconds", @"_minutes", @"_hours", @"_hourMinuteDot", @"_secondDot"];
    });
    return names;
}

static NSArray<NSValue *> *P18ClockLayerIvars(Class clockClass) {
    NSMutableArray<NSValue *> *ivars =
        [NSMutableArray arrayWithCapacity:P18ClockLayerIvarNames().count];
    for (NSString *name in P18ClockLayerIvarNames()) {
        Ivar ivar = class_getInstanceVariable(clockClass, name.UTF8String);
        const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
        if (!ivar || !type || strcmp(type, "@\"CALayer\"") != 0) {
            return nil;
        }
        [ivars addObject:[NSValue valueWithPointer:ivar]];
    }
    return ivars;
}

static BOOL P18ClockMetricMethodsAreAvailable(Class clockClass) {
    SEL selectors[] = {@selector(updateImageAnimated:), @selector(getMetrics:),
                       @selector(applyMetrics:)};
    for (NSUInteger index = 0; index < sizeof(selectors) / sizeof(selectors[0]); index++) {
        Method method = class_getInstanceMethod(clockClass, selectors[index]);
        if (!method || method_getNumberOfArguments(method) != 3) {
            return NO;
        }
        char *returnType = method_copyReturnType(method);
        char *argumentType = method_copyArgumentType(method, 2);
        BOOL valid = returnType && strcmp(returnType, "v") == 0 && argumentType;
        if (valid && index == 0) {
            valid = strcmp(argumentType, "B") == 0 || strcmp(argumentType, "c") == 0;
        } else if (valid) {
            valid = argumentType[0] == '^' || (argumentType[0] == 'r' && argumentType[1] == '^');
        }
        free(returnType);
        free(argumentType);
        if (!valid) {
            return NO;
        }
    }
    return YES;
}

static BOOL P18ClockImageViewSupportsTransition(Class clockClass,
                                                NSArray<NSValue *> **layerIvarsOut) {
    Method updateTime = class_getInstanceMethod(clockClass, @selector(updateUnanimated));
    if (!clockClass || !class_getInstanceMethod(clockClass, @selector(icon)) ||
        !class_getInstanceMethod(clockClass, NSSelectorFromString(@"iconImageInfo")) ||
        !class_getInstanceMethod(clockClass, @selector(layoutSubviews)) ||
        !class_getInstanceMethod(clockClass, @selector(setNeedsLayout)) ||
        !class_getInstanceMethod(clockClass, @selector(layoutIfNeeded)) || !updateTime ||
        strcmp(method_getTypeEncoding(updateTime), "v16@0:8") != 0 ||
        !P18ClockMetricMethodsAreAvailable(clockClass)) {
        return NO;
    }
    NSArray<NSValue *> *layerIvars = P18ClockLayerIvars(clockClass);
    if (!layerIvars) {
        return NO;
    }
    *layerIvarsOut = layerIvars;
    return YES;
}

static CALayer *P18ClockLayerAtIndex(UIView *view, NSArray<NSValue *> *ivars, NSUInteger index) {
    if (index >= ivars.count) {
        return nil;
    }
    Ivar ivar = [ivars[index] pointerValue];
    return object_getIvar(view, ivar);
}

static NSArray *P18CaptureClockLayerOpacities(UIView *view, NSArray<NSValue *> *ivars) {
    NSMutableArray *opacities = [NSMutableArray arrayWithCapacity:ivars.count];
    for (NSUInteger index = 0; index < ivars.count; index++) {
        CALayer *layer = P18ClockLayerAtIndex(view, ivars, index);
        [opacities addObject:layer ? @(layer.opacity) : NSNull.null];
    }
    return opacities;
}

@interface P18ClockIconSizeTransition ()
@property (nonatomic, weak) SBIconImageView *imageView;
@property (nonatomic, strong) id icon;
@property (nonatomic, copy) NSArray<NSValue *> *layerIvars;
@property (nonatomic, copy) NSArray *targetOpacities;
@property (nonatomic) BOOL animated;
@end

@implementation P18ClockIconSizeTransition

+ (void)cancelForImageView:(UIView *)imageView {
    P18ClockIconSizeTransition *transition =
        objc_getAssociatedObject(imageView, &P18ClockIconSizeTransitionKey);
    transition.animated = NO;
    [transition finish];
}

+ (nullable instancetype)beginWithImageView:(nullable UIView *)view animated:(BOOL)animated {
    Class clockClass = NSClassFromString(@"SBHClockApplicationIconImageView");
    NSArray<NSValue *> *layerIvars = nil;
    if (!clockClass || ![view isKindOfClass:clockClass] ||
        !P18ClockImageViewSupportsTransition(clockClass, &layerIvars)) {
        return nil;
    }

    SBIconImageView *imageView = (SBIconImageView *)view;
    id icon = imageView.icon;
    if (!icon) {
        return nil;
    }

    P18ClockIconSizeTransition *previous =
        objc_getAssociatedObject(imageView, &P18ClockIconSizeTransitionKey);
    NSArray *targetOpacities = previous && previous.icon == icon
                                   ? previous.targetOpacities
                                   : P18CaptureClockLayerOpacities(imageView, layerIvars);

    P18ClockIconSizeTransition *transition = [P18ClockIconSizeTransition new];
    transition.imageView = imageView;
    transition.icon = icon;
    transition.layerIvars = layerIvars;
    transition.targetOpacities = targetOpacities;
    transition.animated = animated;
    objc_setAssociatedObject(imageView, &P18ClockIconSizeTransitionKey, transition,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    P18PerformWithoutLayerActions(^{
        for (NSUInteger index = 0; index < transition.layerIvars.count; index++) {
            CALayer *layer = P18ClockLayerAtIndex(imageView, transition.layerIvars, index);
            [layer removeAnimationForKey:P18ClockHandFadeKey];
            if (layer) {
                id target = transition.targetOpacities[index];
                CGFloat opacity = target == NSNull.null ? layer.opacity : [target doubleValue];
                layer.opacity = animated ? 0.0 : opacity;
            }
        }
    });
    return transition;
}

- (BOOL)isCurrentForImageView:(SBIconImageView *)imageView {
    return imageView && imageView.icon == self.icon &&
           objc_getAssociatedObject(imageView, &P18ClockIconSizeTransitionKey) == self;
}

- (void)updateMetrics {
    SBIconImageView *imageView = self.imageView;
    if (![self isCurrentForImageView:imageView]) {
        return;
    }

    P18PerformWithoutLayerActions(^{
        NSMutableArray *targets = [self.targetOpacities mutableCopy];
        // Rebuild hand artwork through Clock's native metrics path without
        // clearing its layer ivars. Layout positions the replacements below.
        ((void (*)(id, SEL, BOOL))objc_msgSend)(imageView, @selector(updateImageAnimated:), NO);
        uint8_t metrics[P18ClockMetricsBufferSize] = {0};
        ((void (*)(id, SEL, void *))objc_msgSend)(imageView, @selector(getMetrics:), metrics);
        ((void (*)(id, SEL, const void *))objc_msgSend)(imageView, @selector(applyMetrics:),
                                                        metrics);
        // applyMetrics: replaces hand layers but leaves their positions unset;
        // Clock's layoutSubviews is the native path that centers those layers.
        [imageView setNeedsLayout];
        [imageView layoutIfNeeded];
        [(SBHClockApplicationIconImageView *)imageView updateUnanimated];

        if (![self isCurrentForImageView:imageView]) {
            return;
        }
        for (NSUInteger index = 0; index < self.layerIvars.count; index++) {
            CALayer *layer = P18ClockLayerAtIndex(imageView, self.layerIvars, index);
            if (!layer) {
                continue;
            }
            id target = targets[index];
            CGFloat opacity = target == NSNull.null ? layer.opacity : [target doubleValue];
            targets[index] = @(opacity);
            [layer removeAnimationForKey:P18ClockHandFadeKey];
            layer.opacity = self.animated ? 0.0 : opacity;
        }
        self.targetOpacities = targets;
    });
}

- (void)finish {
    SBIconImageView *imageView = self.imageView;
    if (!imageView || objc_getAssociatedObject(imageView, &P18ClockIconSizeTransitionKey) != self) {
        return;
    }
    objc_setAssociatedObject(imageView, &P18ClockIconSizeTransitionKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (imageView.icon != self.icon) {
        for (NSUInteger index = 0; index < self.layerIvars.count; index++) {
            [P18ClockLayerAtIndex(imageView, self.layerIvars, index)
                removeAnimationForKey:P18ClockHandFadeKey];
        }
        return;
    }

    P18PerformWithoutLayerActions(^{
        for (NSUInteger index = 0; index < self.layerIvars.count; index++) {
            CALayer *layer = P18ClockLayerAtIndex(imageView, self.layerIvars, index);
            if (!layer) {
                continue;
            }
            [layer removeAnimationForKey:P18ClockHandFadeKey];
            id target = self.targetOpacities[index];
            CGFloat opacity = target == NSNull.null ? layer.opacity : [target doubleValue];
            layer.opacity = opacity;
            if (self.animated && opacity > 0.0) {
                CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
                fade.fromValue = @0.0;
                fade.toValue = @(opacity);
                fade.duration = 0.2;
                fade.additive = NO;
                fade.cumulative = NO;
                [layer addAnimation:fade forKey:P18ClockHandFadeKey];
            }
        }
    });
}

@end
