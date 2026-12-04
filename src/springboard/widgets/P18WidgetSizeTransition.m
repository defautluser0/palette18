#import "P18WidgetSizeTransition.h"
#import "P18WidgetSize.h"

#import "../../private/ChronoUIServices.h"
#import "../../private/SpringBoardHome.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <math.h>

static char P18WidgetSizeTransitionKey;

static CGFloat P18WidgetCornerRadius(CALayer *layer, CGFloat fallback) {
    CALayer *presentation = layer.presentationLayer;
    CGFloat radius = presentation ? presentation.cornerRadius : layer.cornerRadius;
    if (!isfinite(radius) || radius <= 0.0) {
        radius = fallback;
    }
    return isfinite(radius) && radius > 0.0 ? radius : 0.0;
}

static void P18SetWidgetCornerRadius(UIView *view, CGFloat radius) {
    view.clipsToBounds = YES;
    view.layer.cornerCurve = kCACornerCurveContinuous;
    view.layer.cornerRadius = isfinite(radius) && radius > 0.0 ? radius : 0.0;
}

static void P18CollectVisibleWidgetHosts(UIView *view, UIView *image,
                                         NSMutableArray<CHUISWidgetHostViewController *> *hosts) {
    if (view.hidden || view.alpha <= 0.0) {
        return;
    }
    if ([view isKindOfClass:NSClassFromString(@"CHUISWidgetHostViewControllerView")]) {
        CGRect rect = [view convertRect:view.bounds toView:image];
        if (CGRectIntersectsRect(rect, image.bounds)) {
            UIViewController *parent = [(CHUISWidgetHostViewControllerView *)view parentController];
            if ([parent isKindOfClass:NSClassFromString(@"CHUISWidgetHostViewController")] &&
                [parent respondsToSelector:@selector(ensureContentWithTimeout:completion:)] &&
                ![hosts containsObject:(CHUISWidgetHostViewController *)parent]) {
                [hosts addObject:(CHUISWidgetHostViewController *)parent];
            }
        }
        return;
    }
    for (UIView *child in view.subviews) {
        P18CollectVisibleWidgetHosts(child, image, hosts);
    }
}

@interface P18WidgetSizeTransition ()
@property (nonatomic, weak) SBIconView *iconView;
@property (nonatomic, weak) UIView *imageView;
@property (nonatomic, strong) id icon;
@property (nonatomic, strong) UIView *snapshot;
@property (nonatomic) NSUInteger pendingHosts;
@end

@implementation P18WidgetSizeTransition

+ (instancetype)beginWithIconView:(SBIconView *)iconView {
    if (!NSThread.isMainThread || !iconView.window ||
        ![iconView.location isEqualToString:@"SBIconLocationRoot"] ||
        ![iconView respondsToSelector:@selector(currentImageView)] ||
        ![iconView respondsToSelector:@selector(icon)] ||
        ![iconView respondsToSelector:@selector(customIconImageViewController)] ||
        ![iconView.customIconImageViewController
            isKindOfClass:NSClassFromString(@"SBHWidgetStackViewController")]) {
        return nil;
    }
    UIView *image = iconView.currentImageView;
    if (!image.superview || CGRectIsEmpty(image.bounds) || !iconView.icon) {
        return nil;
    }

    P18WidgetSizeTransition *previous =
        objc_getAssociatedObject(iconView, &P18WidgetSizeTransitionKey);
    UIView *snapshot = nil;
    CGFloat cornerRadius = iconView.iconImageInfo.continuousCornerRadius;
    if (previous.icon == iconView.icon && previous.imageView == image &&
        previous.snapshot.superview == image.superview) {
        snapshot = previous.snapshot;
        // A rapid reversal can interrupt the first size animation. Preserve
        // the radius currently on screen so the replacement transition starts
        // from the same native geometry as its presentation frame.
        cornerRadius = P18WidgetCornerRadius(snapshot.layer, cornerRadius);
        previous.snapshot = nil;
    } else {
        [self cancelForIconView:iconView];
        snapshot = [image resizableSnapshotViewFromRect:image.bounds
                                     afterScreenUpdates:NO
                                          withCapInsets:UIEdgeInsetsZero];
        cornerRadius = P18WidgetCornerRadius(image.layer, cornerRadius);
    }
    if (!snapshot) {
        return nil;
    }
    snapshot.userInteractionEnabled = NO;
    CALayer *presentation =
        snapshot.superview ? snapshot.layer.presentationLayer : image.layer.presentationLayer;
    CGRect frame = presentation ? presentation.frame : image.frame;
    if (!isfinite(frame.origin.x) || !isfinite(frame.origin.y) || !isfinite(frame.size.width) ||
        !isfinite(frame.size.height) || CGRectIsEmpty(frame)) {
        [snapshot removeFromSuperview];
        return nil;
    }
    [snapshot.layer removeAllAnimations];
    [UIView performWithoutAnimation:^{
        snapshot.alpha = 1.0;
        snapshot.frame = frame;
        P18SetWidgetCornerRadius(snapshot, cornerRadius);
        [image.superview insertSubview:snapshot aboveSubview:image];
    }];

    P18WidgetSizeTransition *transition = [self new];
    transition.iconView = iconView;
    transition.imageView = image;
    transition.icon = iconView.icon;
    transition.snapshot = snapshot;
    objc_setAssociatedObject(iconView, &P18WidgetSizeTransitionKey, transition,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return transition;
}

+ (void)cancelForIconView:(SBIconView *)iconView {
    P18WidgetSizeTransition *transition =
        objc_getAssociatedObject(iconView, &P18WidgetSizeTransitionKey);
    [transition.snapshot removeFromSuperview];
    transition.snapshot = nil;
    objc_setAssociatedObject(iconView, &P18WidgetSizeTransitionKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (BOOL)isCurrent {
    SBIconView *view = self.iconView;
    return view && view.icon == self.icon && view.currentImageView == self.imageView &&
           objc_getAssociatedObject(view, &P18WidgetSizeTransitionKey) == self;
}

- (void)applyAfterLayout {
    if (![self isCurrent] || self.snapshot.superview != self.imageView.superview) {
        [self discard];
        return;
    }
    UIView *snapshot = self.snapshot;
    // The caller invokes this from the same UIKit transaction as the icon and
    // list geometry. Keep widget artwork on that curve when a resize is
    // interrupted instead of starting a separate Core Animation group.
    snapshot.frame = [self.imageView convertRect:self.imageView.bounds toView:snapshot.superview];
    // SBHWidgetStackViewController derives this radius from the target
    // SBIconImageInfo. Apply that same metric to the cover in the caller's
    // size-change animation transaction, so the mask tracks the native widget.
    CGFloat targetCornerRadius = self.iconView.iconImageInfo.continuousCornerRadius;
    if (isfinite(targetCornerRadius) && targetCornerRadius > 0.0) {
        P18SetWidgetCornerRadius(snapshot, targetCornerRadius);
    }
}

- (void)finishGeometry:(BOOL)finished {
    if (![self isCurrent]) {
        return;
    }
    if (!finished) {
        [self discard];
        return;
    }

    // The resized cover still owns the frame at this point. Let the stack
    // attach and lay out its live replacement outside the geometry animation.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self isCurrent]) {
            return;
        }
        UIWindow *window = self.snapshot.window;
        if (!window || self.snapshot.superview != self.imageView.superview ||
            !CGRectIntersectsRect([self.imageView convertRect:self.imageView.bounds toView:window],
                                  window.bounds)) {
            [self discard];
            return;
        }
        P18RefreshStagedWidgetHost(self.iconView);
        if (![self isCurrent]) {
            [self discard];
            return;
        }
        NSMutableArray<CHUISWidgetHostViewController *> *hosts = [NSMutableArray array];
        P18CollectVisibleWidgetHosts(self.imageView, self.imageView, hosts);
        self.pendingHosts = hosts.count;

        // Keep the laid-out cover while the replacement renderer produces content.
        for (CHUISWidgetHostViewController *host in hosts) {
            [host ensureContentWithTimeout:1.0
                                completion:^(NSError *error) {
                                    (void)error;
                                    dispatch_async(dispatch_get_main_queue(), ^{
                                        if (![self isCurrent]) {
                                            return;
                                        }
                                        if (self.pendingHosts) {
                                            self.pendingHosts--;
                                        }
                                        [self removeCoverIfReady];
                                    });
                                }];
        }
        [self removeCoverIfReady];
    });
}

- (void)removeCoverIfReady {
    if (![self isCurrent] || self.pendingHosts) {
        return;
    }
    [self discard];
}

- (void)discard {
    [self.snapshot removeFromSuperview];
    self.snapshot = nil;
    SBIconView *view = self.iconView;
    if (view && objc_getAssociatedObject(view, &P18WidgetSizeTransitionKey) == self) {
        objc_setAssociatedObject(view, &P18WidgetSizeTransitionKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

@end
