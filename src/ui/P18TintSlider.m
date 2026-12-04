#import "P18TintSlider.h"
#import "../private/UIKit.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

@implementation P18TintSlider {
    CAGradientLayer *_gradientLayer;
    UIView *_thumbContainer;
    UIView *_thumbContent;
    CAShapeLayer *_thumbBorder;
    CAShapeLayer *_thumbMask;
    CALayer *_softShadow;
    UIPanGestureRecognizer *_panGesture;
    CGFloat _startPanCenter;
    BOOL _pressed;
}

- (instancetype)initWithAccessibilityLabel:(NSString *)label {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
        self.accessibilityLabel = label;
        _value = 0.5;
        _gradientLayer = [CAGradientLayer layer];
        _gradientLayer.startPoint = CGPointMake(0.0, 0.5);
        _gradientLayer.endPoint = CGPointMake(1.0, 0.5);
        _gradientLayer.cornerCurve = kCACornerCurveContinuous;
        _gradientLayer.borderWidth = 2.0;
        _gradientLayer.borderColor = [UIColor colorWithWhite:0.0 alpha:0.1].CGColor;
        [self.layer addSublayer:_gradientLayer];

        _thumbContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _thumbContainer.userInteractionEnabled = NO;
        _thumbContainer.layer.shadowOpacity = 0.16;
        _thumbContainer.layer.shadowRadius = 3.5;
        _thumbContainer.layer.shadowOffset = CGSizeMake(1.0, 5.5);
        [self addSubview:_thumbContainer];
        _softShadow = [CALayer layer];
        _softShadow.shadowOpacity = 0.16;
        _softShadow.shadowRadius = 6.5;
        _softShadow.shadowOffset = CGSizeZero;
        [_thumbContainer.layer addSublayer:_softShadow];

        _thumbContent = [[UIView alloc] initWithFrame:CGRectZero];
        _thumbContent.userInteractionEnabled = NO;
        _thumbMask = [CAShapeLayer layer];
        _thumbContent.layer.mask = _thumbMask;
        [_thumbContainer addSubview:_thumbContent];
        _thumbBorder = [CAShapeLayer layer];
        _thumbBorder.fillColor = UIColor.clearColor.CGColor;
        _thumbBorder.strokeColor = UIColor.whiteColor.CGColor;
        _thumbBorder.lineWidth = 6.0;
        [_thumbContainer.layer addSublayer:_thumbBorder];

        _panGesture = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                              action:@selector(didPan:)];
        _panGesture.cancelsTouchesInView = NO;
        [self addGestureRecognizer:_panGesture];
        [self updateAccessibilityValue];
    }
    return self;
}

- (UIGestureRecognizer *)sliderGestureRecognizer {
    return _panGesture;
}

- (void)setValue:(CGFloat)value {
    CGFloat clamped = isfinite(value) ? MIN(1.0, MAX(0.0, value)) : 0.0;
    if (_value == clamped)
        return;
    _value = clamped;
    [self setNeedsLayout];
    [self updateAccessibilityValue];
}

- (void)setGradientColors:(NSArray<UIColor *> *)gradientColors {
    _gradientColors = [gradientColors copy];
    NSMutableArray *colors = [NSMutableArray arrayWithCapacity:_gradientColors.count];
    for (UIColor *color in _gradientColors) {
        [colors addObject:(__bridge id)color.CGColor];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    _gradientLayer.colors = colors;
    [CATransaction commit];
}

- (void)setThumbColor:(UIColor *)thumbColor {
    _thumbColor = thumbColor;
    _thumbContent.backgroundColor = thumbColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat height = MIN(34.0, CGRectGetHeight(self.bounds));
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat scale = MAX(1.0, self.traitCollection.displayScale);
    CGFloat x = round(MAX(0.0, width - height) * self.value * scale) / scale;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    BOOL rightToLeft =
        self.traitCollection.layoutDirection == UITraitEnvironmentLayoutDirectionRightToLeft;
    _gradientLayer.startPoint = CGPointMake(rightToLeft ? 1.0 : 0.0, 0.5);
    _gradientLayer.endPoint = CGPointMake(rightToLeft ? 0.0 : 1.0, 0.5);
    _gradientLayer.frame =
        CGRectMake(0.0, (CGRectGetHeight(self.bounds) - height) * 0.5, width, height);
    _gradientLayer.cornerRadius = height * 0.5;
    _thumbContainer.bounds = CGRectMake(0.0, 0.0, height, height);
    _thumbContainer.center = CGPointMake(x + height * 0.5, CGRectGetMidY(self.bounds));
    _thumbContent.bounds = _thumbContainer.bounds;
    _thumbContent.center = CGPointMake(height * 0.5, height * 0.5);
    _thumbBorder.frame = _thumbContainer.bounds;
    _thumbMask.frame = _thumbContainer.bounds;
    _softShadow.frame = _thumbContainer.bounds;
    CGPathRef path =
        [UIBezierPath bezierPathWithOvalInRect:CGRectInset(_thumbContainer.bounds, 3.0, 3.0)]
            .CGPath;
    _thumbBorder.path = path;
    _thumbMask.path = path;
    _thumbContainer.layer.shadowPath = path;
    _softShadow.shadowPath = path;
    [CATransaction commit];
}

- (void)setPressed:(BOOL)pressed {
    if (_pressed == pressed)
        return;
    _pressed = pressed;
    void (^changes)(void) = ^{
        self->_thumbContent.transform =
            pressed ? CGAffineTransformMakeScale(0.9, 0.9) : CGAffineTransformIdentity;
    };
    SEL selector =
        @selector(_animateUsingSpringWithDampingRatio:response:tracking:dampingRatioSmoothing:
                  responseSmoothing:targetSmoothing:projectionDeceleration:animations:completion:);
    if ([UIView respondsToSelector:selector]) {
        [UIView _animateUsingSpringWithDampingRatio:1.0
                                           response:0.1
                                           tracking:pressed
                              dampingRatioSmoothing:0.0
                                  responseSmoothing:0.0
                                    targetSmoothing:0.0
                             projectionDeceleration:0.0
                                         animations:changes
                                         completion:nil];
    } else {
        [UIView animateWithDuration:0.3
                              delay:0.0
             usingSpringWithDamping:1.0
              initialSpringVelocity:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState
                         animations:changes
                         completion:nil];
    }
}

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    (void)touch;
    (void)event;
    [self setPressed:YES];
    return YES;
}

- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    (void)touch;
    (void)event;
    [self setPressed:NO];
}

- (void)cancelTrackingWithEvent:(UIEvent *)event {
    (void)event;
    [self setPressed:NO];
}

- (void)didPan:(UIPanGestureRecognizer *)gesture {
    if (gesture.state == UIGestureRecognizerStateBegan) {
        _startPanCenter = _thumbContainer.center.x;
        [self sendActionsForControlEvents:UIControlEventEditingDidBegin];
    } else if (gesture.state == UIGestureRecognizerStateChanged ||
               gesture.state == UIGestureRecognizerStateEnded) {
        CGFloat width =
            MAX(1.0, CGRectGetWidth(self.bounds) - CGRectGetWidth(_thumbContainer.bounds));
        CGFloat center = _startPanCenter + [gesture translationInView:self].x;
        self.value = (center - CGRectGetWidth(_thumbContainer.bounds) * 0.5) / width;
        [self layoutIfNeeded];
        [self sendActionsForControlEvents:UIControlEventValueChanged];
        if (gesture.state == UIGestureRecognizerStateEnded)
            [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
    } else if (gesture.state == UIGestureRecognizerStateCancelled ||
               gesture.state == UIGestureRecognizerStateFailed) {
        [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
        [self setPressed:NO];
    }
}

- (void)accessibilityIncrement {
    [self changeAccessibilityValueBy:0.01];
}

- (void)accessibilityDecrement {
    [self changeAccessibilityValueBy:-0.01];
}

- (void)changeAccessibilityValueBy:(CGFloat)delta {
    [self sendActionsForControlEvents:UIControlEventEditingDidBegin];
    self.value += delta;
    [self sendActionsForControlEvents:UIControlEventValueChanged];
    [self sendActionsForControlEvents:UIControlEventEditingDidEnd];
}

- (void)updateAccessibilityValue {
    self.accessibilityValue = [NSString stringWithFormat:@"%.0f%%", self.value * 100.0];
}

@end
