#import "P18IconImageSizeTransition.h"
#import "../layout/P18IconAccessoryUpdate.h"
#import "../../private/SpringBoardHome.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>

static NSString *const P18IconGeometryAnimationPrefix = @"P18IconGeometry.";
static NSString *const P18FolderBackgroundAnimationKey = @"P18FolderIconBackgroundSize";
static const NSTimeInterval P18FolderTransitionDuration = 0.3;

static CGRect P18PresentationFrame(UIView *view);
static void P18CaptureImageGeometry(UIView *view, UIView *background, NSUInteger depth,
                                    NSUInteger maximumDepth, NSMutableArray *samples);
static BOOL P18IsInImageTree(UIView *view, UIView *root, UIView *background);
static void P18ReplaceGeometryAnimations(CALayer *layer, CGRect startBounds, CGPoint startPosition);
static NSString *P18NextGeometryAnimationKey(CALayer *layer, NSString *base);
static BOOL P18LayerHasNativeGeometryAnimation(CALayer *layer, NSString *keyPath);
static void P18AnimateFolderBackground(UIView *background, CGRect previousFrame);
static BOOL P18AnimationContainsTransform(CAAnimation *animation);

@interface P18IconGeometrySample : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic) CGRect bounds;
@property (nonatomic) CGPoint position;
@end

@implementation P18IconGeometrySample
@end

@interface P18IconImageSizeTransition ()
@property (nonatomic, weak) SBIconView *iconView;
@property (nonatomic, weak) UIView *imageView;
@property (nonatomic, strong) id iconIdentity;
@property (nonatomic, weak) UIView *backgroundView;
@property (nonatomic) CGRect backgroundFrame;
@property (nonatomic, copy) NSArray<P18IconGeometrySample *> *samples;
@end

@implementation P18IconImageSizeTransition

+ (nullable instancetype)beginWithIconView:(SBIconView *)iconView {
    UIView *imageView = [iconView _iconImageView];
    Class imageClass = NSClassFromString(@"SBIconImageView");
    if (!imageView || !imageClass || ![imageView isKindOfClass:imageClass] ||
        ![imageView respondsToSelector:@selector(icon)]) {
        return nil;
    }

    id icon = [(SBIconImageView *)imageView icon];
    if (!icon) {
        return nil;
    }

    P18IconImageSizeTransition *transition = [self new];
    transition.iconView = iconView;
    transition.imageView = imageView;
    transition.iconIdentity = icon;

    UIView *background = nil;
    BOOL folder = [imageView isKindOfClass:NSClassFromString(@"SBFolderIconImageView")];
    if (folder && [imageView respondsToSelector:@selector(backgroundView)]) {
        UIView *candidate = [(SBFolderIconImageView *)imageView backgroundView];
        if (candidate.superview == imageView) {
            background = candidate;
        }
    }
    transition.backgroundView = background;
    transition.backgroundFrame = P18PresentationFrame(background);

    NSMutableArray<P18IconGeometrySample *> *samples = [NSMutableArray array];
    NSAssert(NSThread.isMainThread, @"Icon image transitions must run on the main thread");
    NSUInteger depth = folder ? 3 : 0;
    P18CaptureImageGeometry(imageView, background, 0, depth, samples);
    transition.samples = samples;
    return transition;
}

+ (void)cancelForImageView:(UIView *)imageView {
    if (!imageView) {
        return;
    }
    for (NSString *key in imageView.layer.animationKeys.copy) {
        if ([key hasPrefix:P18IconGeometryAnimationPrefix]) {
            [imageView.layer removeAnimationForKey:key];
        }
    }
    [imageView.layer removeAnimationForKey:P18FolderBackgroundAnimationKey];
    for (UIView *child in imageView.subviews) {
        [self cancelForImageView:child];
    }
}

- (void)applyAfterLayout {
    NSAssert(NSThread.isMainThread, @"Icon image transitions must run on the main thread");

    UIView *imageView = self.imageView;
    Class imageClass = NSClassFromString(@"SBIconImageView");
    if (!imageView || !imageClass || ![imageView isKindOfClass:imageClass] ||
        [(SBIconImageView *)imageView icon] != self.iconIdentity) {
        return;
    }

    UIView *background = self.backgroundView;
    for (P18IconGeometrySample *sample in self.samples) {
        UIView *view = sample.view;
        if (!view || !P18IsInImageTree(view, imageView, background)) {
            continue;
        }
        P18ReplaceGeometryAnimations(view.layer, sample.bounds, sample.position);
    }

    // The material is intentionally scaled as a whole so its backdrop and mask
    // follow the folder image. Its internal UIKit subtree is never touched.
    if (background && background.superview == imageView) {
        P18AnimateFolderBackground(background, self.backgroundFrame);
    }
    P18FinishIconAccessorySizeLayout(self.iconView);
}

@end

static CGRect P18PresentationFrame(UIView *view) {
    if (!view) {
        return CGRectNull;
    }
    CALayer *presentation = view.layer.presentationLayer;
    return presentation ? presentation.frame : view.frame;
}

static void P18CaptureImageGeometry(UIView *view, UIView *background, NSUInteger depth,
                                    NSUInteger maximumDepth,
                                    NSMutableArray<P18IconGeometrySample *> *samples) {
    if (view != background) {
        P18IconGeometrySample *sample = [P18IconGeometrySample new];
        sample.view = view;
        // Native size changes add a delta from the preceding model geometry.
        // Sampling presentation geometry would reset the velocity on a rapid
        // reversal instead of letting the earlier additive animation finish.
        sample.bounds = view.layer.bounds;
        sample.position = view.layer.position;
        [samples addObject:sample];
    }
    if (depth >= maximumDepth) {
        return;
    }
    for (UIView *child in view.subviews) {
        if (child == background) {
            continue;
        }
        P18CaptureImageGeometry(child, background, depth + 1, maximumDepth, samples);
    }
}

static BOOL P18IsInImageTree(UIView *view, UIView *root, UIView *background) {
    if (view == root || ![view isDescendantOfView:root]) {
        return view == root;
    }
    for (UIView *ancestor = view; ancestor && ancestor != root; ancestor = ancestor.superview) {
        if (ancestor == background) {
            return NO;
        }
    }
    return YES;
}

static BOOL P18AnimationContainsGeometry(CAAnimation *animation, BOOL *containsOther) {
    if ([animation isKindOfClass:CAPropertyAnimation.class]) {
        NSString *path = [(CAPropertyAnimation *)animation keyPath];
        BOOL geometry = [path isEqualToString:@"bounds"] || [path hasPrefix:@"bounds."] ||
                        [path isEqualToString:@"position"];
        if (!geometry) {
            *containsOther = YES;
        }
        return geometry;
    }
    if ([animation isKindOfClass:CAAnimationGroup.class]) {
        BOOL containsGeometry = NO;
        for (CAAnimation *child in [(CAAnimationGroup *)animation animations]) {
            containsGeometry |= P18AnimationContainsGeometry(child, containsOther);
        }
        return containsGeometry;
    }
    *containsOther = YES;
    return NO;
}

static BOOL P18IsFiniteRect(CGRect rect) {
    return isfinite(rect.origin.x) && isfinite(rect.origin.y) && isfinite(rect.size.width) &&
           isfinite(rect.size.height);
}

static BOOL P18IsFinitePoint(CGPoint point) {
    return isfinite(point.x) && isfinite(point.y);
}

static void P18ReplaceGeometryAnimations(CALayer *layer, CGRect startBounds,
                                         CGPoint startPosition) {
    CGRect targetBounds = layer.bounds;
    CGPoint targetPosition = layer.position;
    if (!P18IsFiniteRect(startBounds) || !P18IsFinitePoint(startPosition) ||
        !P18IsFiniteRect(targetBounds) || !P18IsFinitePoint(targetPosition) ||
        targetBounds.size.width <= 0.0 || targetBounds.size.height <= 0.0) {
        return;
    }

    CGSize startSize = startBounds.size;
    CGSize targetSize = targetBounds.size;
    CGSize sizeDelta =
        CGSizeMake(startSize.width - targetSize.width, startSize.height - targetSize.height);
    CGPoint positionDelta =
        CGPointMake(startPosition.x - targetPosition.x, startPosition.y - targetPosition.y);
    BOOL sizeChanged = !CGSizeEqualToSize(sizeDelta, CGSizeZero);
    BOOL positionChanged = !CGPointEqualToPoint(positionDelta, CGPointZero);
    if (!sizeChanged && !positionChanged) {
        return;
    }

    CAMediaTimingFunction *timing =
        [CAMediaTimingFunction functionWithControlPoints:0.42f:0.0f:0.58f:1.0f];
    if (sizeChanged && !P18LayerHasNativeGeometryAnimation(layer, @"bounds.size")) {
        CABasicAnimation *boundsSize = [CABasicAnimation animationWithKeyPath:@"bounds.size"];
        boundsSize.fromValue = [NSValue valueWithCGSize:sizeDelta];
        boundsSize.toValue = [NSValue valueWithCGSize:CGSizeZero];
        boundsSize.duration = P18FolderTransitionDuration;
        boundsSize.timingFunction = timing;
        boundsSize.additive = YES;
        [layer addAnimation:boundsSize forKey:P18NextGeometryAnimationKey(layer, @"bounds.size")];
    }
    if (positionChanged && !P18LayerHasNativeGeometryAnimation(layer, @"position")) {
        CABasicAnimation *position = [CABasicAnimation animationWithKeyPath:@"position"];
        position.fromValue = [NSValue valueWithCGPoint:positionDelta];
        position.toValue = [NSValue valueWithCGPoint:CGPointZero];
        position.duration = P18FolderTransitionDuration;
        position.timingFunction = timing;
        position.additive = YES;
        [layer addAnimation:position forKey:P18NextGeometryAnimationKey(layer, @"position")];
    }
}

static NSString *P18NextGeometryAnimationKey(CALayer *layer, NSString *base) {
    base = [P18IconGeometryAnimationPrefix stringByAppendingString:base];
    if (![layer animationForKey:base]) {
        return base;
    }
    for (NSUInteger suffix = 2; suffix < NSUIntegerMax; suffix++) {
        NSString *key = [NSString stringWithFormat:@"%@-%lu", base, (unsigned long)suffix];
        if (![layer animationForKey:key]) {
            return key;
        }
    }
    return [base stringByAppendingFormat:@"-%@", NSUUID.UUID.UUIDString];
}

static BOOL P18AnimationContainsKeyPath(CAAnimation *animation, NSString *keyPath) {
    if ([animation isKindOfClass:CAPropertyAnimation.class]) {
        NSString *candidate = [(CAPropertyAnimation *)animation keyPath];
        if ([keyPath isEqualToString:@"bounds.size"]) {
            return
                [candidate isEqualToString:@"bounds"] || [candidate isEqualToString:@"bounds.size"];
        }
        return [candidate isEqualToString:keyPath];
    }
    if ([animation isKindOfClass:CAAnimationGroup.class]) {
        for (CAAnimation *child in [(CAAnimationGroup *)animation animations]) {
            if (P18AnimationContainsKeyPath(child, keyPath)) {
                return YES;
            }
        }
    }
    return NO;
}

static BOOL P18LayerHasNativeGeometryAnimation(CALayer *layer, NSString *keyPath) {
    for (NSString *key in layer.animationKeys) {
        if (![key hasPrefix:P18IconGeometryAnimationPrefix] &&
            P18AnimationContainsKeyPath([layer animationForKey:key], keyPath)) {
            return YES;
        }
    }
    return NO;
}

void P18AnimateIconAccessoryPosition(UIView *accessoryView, CGPoint startPosition) {
    if (!accessoryView) {
        return;
    }
    P18ReplaceGeometryAnimations(accessoryView.layer, accessoryView.layer.bounds, startPosition);
}

static void P18AnimateFolderBackground(UIView *background, CGRect previousFrame) {
    CALayer *layer = background.layer;
    CGSize targetSize = layer.bounds.size;
    if (CGRectIsNull(previousFrame) || CGRectIsEmpty(previousFrame) ||
        !P18IsFiniteRect(previousFrame) || !isfinite(targetSize.width) ||
        !isfinite(targetSize.height) || targetSize.width <= 0.0 || targetSize.height <= 0.0 ||
        !CATransform3DIsIdentity(layer.transform)) {
        return;
    }

    // Avoid applying the whole-material scale over a native bounds/transform
    // transition if one is present.
    for (NSString *key in layer.animationKeys) {
        if ([key isEqualToString:P18FolderBackgroundAnimationKey]) {
            continue;
        }
        CAAnimation *animation = [layer animationForKey:key];
        BOOL containsOther = NO;
        if (P18AnimationContainsGeometry(animation, &containsOther) && !containsOther) {
            return;
        }
        if (P18AnimationContainsTransform(animation)) {
            return;
        }
    }

    CABasicAnimation *horizontal = [CABasicAnimation animationWithKeyPath:@"transform.scale.x"];
    horizontal.fromValue = @(previousFrame.size.width / targetSize.width);
    horizontal.toValue = @1.0;
    CABasicAnimation *vertical = [CABasicAnimation animationWithKeyPath:@"transform.scale.y"];
    vertical.fromValue = @(previousFrame.size.height / targetSize.height);
    vertical.toValue = @1.0;
    CABasicAnimation *position = [CABasicAnimation animationWithKeyPath:@"position"];
    CGPoint start =
        CGPointMake(CGRectGetMinX(previousFrame) + layer.anchorPoint.x * previousFrame.size.width,
                    CGRectGetMinY(previousFrame) + layer.anchorPoint.y * previousFrame.size.height);
    position.fromValue = [NSValue valueWithCGPoint:start];
    position.toValue = [NSValue valueWithCGPoint:layer.position];

    CAAnimationGroup *group = [CAAnimationGroup animation];
    group.animations = @[horizontal, vertical, position];
    group.duration = P18FolderTransitionDuration;
    for (CAAnimation *animation in group.animations) {
        animation.duration = group.duration;
    }
    group.timingFunction =
        [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [layer addAnimation:group forKey:P18FolderBackgroundAnimationKey];
}

static BOOL P18AnimationContainsTransform(CAAnimation *animation) {
    if ([animation isKindOfClass:CAPropertyAnimation.class]) {
        return [[(CAPropertyAnimation *)animation keyPath] hasPrefix:@"transform"];
    }
    if ([animation isKindOfClass:CAAnimationGroup.class]) {
        for (CAAnimation *child in [(CAAnimationGroup *)animation animations]) {
            if (P18AnimationContainsTransform(child)) {
                return YES;
            }
        }
    }
    return NO;
}
