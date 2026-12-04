#import "P18WallpaperDimButton.h"
#import "P18Localization.h"
#import "../private/BaseBoardUI.h"
#import "../private/QuartzCore.h"
#import "../private/UIKit.h"

@interface P18WallpaperDimButton ()
@property (nonatomic, strong) BSUICAPackageView *packageView;
@property (nonatomic, readwrite, getter=isDimmed) BOOL dimmed;
@end

@implementation P18WallpaperDimButton

- (instancetype)initWithFrame:(CGRect)frame {
    Class packageClass = NSClassFromString(@"BSUICAPackageView");
    Class filterClass = NSClassFromString(@"CAFilter");
    NSURL *url = [P18ResourceBundle() URLForResource:@"Dim Icon Asset" withExtension:@"ca"];
    if (!url || ![packageClass instancesRespondToSelector:@selector(initWithURL:)] ||
        ![packageClass instancesRespondToSelector:@selector(setState:animated:)] ||
        ![filterClass respondsToSelector:@selector(filterWithType:)]) {
        static dispatch_once_t reportUnavailable;
        dispatch_once(&reportUnavailable, ^{
            NSLog(@"Palette18: wallpaper dim button unavailable (%@)",
                  url ? @"missing BSUICAPackageView or CAFilter API"
                      : @"missing Dim Icon Asset.ca");
        });
        return nil;
    }
    if ((self = [super initWithFrame:frame])) {
        // iOS 18 sizes this control to its large-scale eyedropper button.
        UIButton *sizingButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [sizingButton
            setPreferredSymbolConfiguration:[UIImageSymbolConfiguration
                                                configurationWithScale:UIImageSymbolScaleLarge]
                            forImageInState:UIControlStateNormal];
        [sizingButton setImage:[UIImage systemImageNamed:@"eyedropper"]
                      forState:UIControlStateNormal];
        [sizingButton sizeToFit];
        self.bounds = (CGRect){CGPointZero, sizingButton.bounds.size};

        _packageView = [[packageClass alloc] initWithURL:url];
        if (!_packageView.layer.sublayers.count) {
            static dispatch_once_t reportEmptyAnimation;
            dispatch_once(&reportEmptyAnimation, ^{
                NSLog(@"Palette18: could not load animation layers from Dim Icon Asset.ca");
            });
            return nil;
        }
        _packageView.frame = self.bounds;
        _packageView.userInteractionEnabled = NO;
        _packageView.layer.allowsGroupOpacity = NO;
        [self addSubview:_packageView];
        [_packageView setState:@"not dim" animated:NO];
        [self updateFilters];

        self.pointerInteractionEnabled = YES;
        self.pointerStyleProvider = ^UIPointerStyle *(UIButton *button, UIPointerEffect *effect,
                                                      __unused UIPointerShape *shape) {
            return [UIPointerStyle
                styleWithEffect:effect
                          shape:[UIPointerShape
                                    shapeWithRoundedRect:CGRectInset(button.bounds, -8.0, -8.0)]];
        };
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.packageView.frame = self.bounds;
}

- (CGSize)sizeThatFits:(CGSize)size {
    (void)size;
    return self.bounds.size;
}

- (CGSize)intrinsicContentSize {
    return self.bounds.size;
}

- (void)setDimmed:(BOOL)dimmed animated:(BOOL)animated {
    if (_dimmed == dimmed) {
        return;
    }
    _dimmed = dimmed;
    [CATransaction begin];
    [self.packageView setState:dimmed ? @"dim" : @"not dim" animated:animated];
    [self updateFilters];
    [CATransaction commit];
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (self.packageView &&
        [UIButton respondsToSelector:@selector(_setVisuallyHighlighted:forViews:initialPress:)]) {
        [UIButton _setVisuallyHighlighted:highlighted
                                 forViews:@[self.packageView]
                             initialPress:highlighted];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection
            hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateFilters];
    }
}

- (void)updateFilters {
    BOOL light = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleLight;
    Class filterClass = NSClassFromString(@"CAFilter");
    self.layer.compositingFilter = [filterClass filterWithType:light ? @"plusD" : @"plusL"];
    CAFilter *monochrome = [filterClass filterWithType:@"colorMonochrome"];
    UIColor *color =
        [(light ? UIColor.blackColor : UIColor.whiteColor) colorWithAlphaComponent:0.54];
    [monochrome setValue:(__bridge id)color.CGColor forKey:@"inputColor"];
    [monochrome setValue:@0 forKey:@"inputBias"];
    [monochrome setValue:@1 forKey:@"inputAmount"];
    self.layer.filters = monochrome ? @[monochrome] : nil;
}

@end
