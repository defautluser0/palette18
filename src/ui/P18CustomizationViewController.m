#import "P18CustomizationViewController.h"
#import "P18Localization.h"
#import "P18WallpaperDimButton.h"
#import "P18IconSizeControl.h"
#import "P18TintSlider.h"
#import "../customization/P18ColorUtility.h"
#import "../customization/P18HomeScreenConfiguration.h"
#import "../customization/P18HomeScreenTint.h"
#import "../private/BaseBoard.h"
#import "../private/BaseBoardUI.h"
#import "../private/QuartzCore.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static const CGFloat P18StyleCardSpacing = 8.0;
static const CGFloat P18StyleBottomSpacing = 18.0;
static const CGFloat P18TintControlsHeight = 143.0;

@interface P18StyleCard : UIControl
@property (nonatomic, readonly) P18HomeScreenStyle style;
@property (nonatomic, strong, nullable) BSUICAPackageView *packageView;
- (instancetype)initWithStyle:(P18HomeScreenStyle)style
                        title:(NSString *)title
                  artworkSize:(CGSize)artworkSize;
- (void)updateArtworkSize:(CGSize)artworkSize;
- (void)setSelectedStyle:(BOOL)selected animated:(BOOL)animated;
@end

@implementation P18StyleCard {
    UIView *_artworkContainer;
    UIView *_selectionBorder;
    UILabel *_titleLabel;
    NSLayoutConstraint *_heightConstraint;
    NSLayoutConstraint *_artworkWidthConstraint;
    NSLayoutConstraint *_artworkHeightConstraint;
    CGFloat _artworkHeight;
    BOOL _hasSelection;
    BOOL _selectedStyle;
    CAFilter *_highlightFilter;
    UIFont *_baseTitleFont;
}

- (instancetype)initWithStyle:(P18HomeScreenStyle)style
                        title:(NSString *)title
                  artworkSize:(CGSize)artworkSize {
    if ((self = [super initWithFrame:CGRectZero])) {
        _style = style;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = UIColor.clearColor;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitButton;
        self.accessibilityLabel = title;

        _artworkContainer = [[UIView alloc] initWithFrame:CGRectZero];
        _artworkContainer.translatesAutoresizingMaskIntoConstraints = NO;
        _artworkContainer.backgroundColor = UIColor.clearColor;
        _artworkContainer.userInteractionEnabled = NO;
        _artworkContainer.layer.allowsGroupOpacity = NO;
        _highlightFilter = [NSClassFromString(@"CAFilter") filterWithType:@"colorMonochrome"];
        if (_highlightFilter) {
            [_highlightFilter setValue:@"selectionFilter" forKey:@"name"];
            [_highlightFilter setValue:(__bridge id)UIColor.blackColor.CGColor
                                forKey:@"inputColor"];
            [_highlightFilter setValue:@0.0 forKey:@"inputAmount"];
        }
        [self addSubview:_artworkContainer];

        NSString *packageName = [NSString stringWithFormat:@"choice-%ld", (long)style];
        NSURL *packageURL = [P18ResourceBundle() URLForResource:packageName withExtension:@"ca"];
        Class packageClass = NSClassFromString(@"BSUICAPackageView");
        if (packageURL && packageClass &&
            [packageClass instancesRespondToSelector:@selector(initWithURL:)]) {
            BSUICAPackageView *packageView = [[packageClass alloc] initWithURL:packageURL];
            if (packageView.layer.sublayers.count > 0) {
                packageView.frame = (CGRect){CGPointZero, artworkSize};
                packageView.userInteractionEnabled = NO;
                [_artworkContainer addSubview:packageView];
                self.packageView = packageView;
                packageView.layer.allowsGroupOpacity = NO;
                if (_highlightFilter)
                    packageView.layer.filters = @[_highlightFilter];
            }
        }

        _selectionBorder = [[UIView alloc] initWithFrame:CGRectZero];
        _selectionBorder.translatesAutoresizingMaskIntoConstraints = NO;
        _selectionBorder.userInteractionEnabled = NO;
        _selectionBorder.backgroundColor = UIColor.clearColor;
        _selectionBorder.layer.cornerRadius = 18.0;
        _selectionBorder.layer.cornerCurve = kCACornerCurveContinuous;
        _selectionBorder.layer.borderWidth = 3.0;
        [_artworkContainer addSubview:_selectionBorder];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        _baseTitleFont = [UIFont systemFontOfSize:14.0];
        _titleLabel.font = [UIFontMetrics.defaultMetrics scaledFontForFont:_baseTitleFont];
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.numberOfLines = 2;
        BOOL isPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
        CGFloat shortSide =
            MIN(UIScreen.mainScreen.bounds.size.width, UIScreen.mainScreen.bounds.size.height);
        _titleLabel.preferredMaxLayoutWidth = isPad ? 89.6 : (shortSide < 375.0 ? 73.6 : 80.0);
        _titleLabel.adjustsFontForContentSizeCategory = NO;
        _titleLabel.minimumScaleFactor = 0.8;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.text = title;
        _titleLabel.isAccessibilityElement = NO;
        [self addSubview:_titleLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_artworkContainer.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_artworkContainer.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            (_artworkWidthConstraint =
                 [_artworkContainer.widthAnchor constraintEqualToConstant:artworkSize.width]),
            (_artworkHeightConstraint =
                 [_artworkContainer.heightAnchor constraintEqualToConstant:artworkSize.height]),
            [_selectionBorder.leadingAnchor constraintEqualToAnchor:_artworkContainer.leadingAnchor
                                                           constant:-5.0],
            [_selectionBorder.trailingAnchor
                constraintEqualToAnchor:_artworkContainer.trailingAnchor
                               constant:5.0],
            [_selectionBorder.topAnchor constraintEqualToAnchor:_artworkContainer.topAnchor
                                                       constant:-5.0],
            [_selectionBorder.bottomAnchor constraintEqualToAnchor:_artworkContainer.bottomAnchor
                                                          constant:5.0],
            [_titleLabel.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [_titleLabel.widthAnchor
                constraintGreaterThanOrEqualToAnchor:_artworkContainer.widthAnchor],
            [_titleLabel.topAnchor constraintEqualToAnchor:_artworkContainer.bottomAnchor
                                                  constant:7.0],
            [_titleLabel.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];
        _artworkHeight = artworkSize.height;
        _heightConstraint = [self.heightAnchor
            constraintGreaterThanOrEqualToConstant:artworkSize.height +
                                                   _titleLabel.font.lineHeight + 7.0];
        _heightConstraint.active = YES;

        [self setSelectedStyle:NO animated:NO];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.packageView.frame = _artworkContainer.bounds;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    UIFont *font = [UIFontMetrics.defaultMetrics scaledFontForFont:_baseTitleFont
                                     compatibleWithTraitCollection:self.traitCollection];
    if (![font isEqual:_titleLabel.font]) {
        _titleLabel.font = font;
        _heightConstraint.constant = _artworkHeight + font.lineHeight + 7.0;
    }
    [self updateSelectionColorsAnimated:NO];
}

- (void)updateArtworkSize:(CGSize)artworkSize {
    _artworkWidthConstraint.constant = artworkSize.width;
    _artworkHeightConstraint.constant = artworkSize.height;
    _artworkHeight = artworkSize.height;
    _heightConstraint.constant = artworkSize.height + _titleLabel.font.lineHeight + 7.0;
    [self setNeedsLayout];
}

- (void)setSelectedStyle:(BOOL)selected animated:(BOOL)animated {
    if (_hasSelection && _selectedStyle == selected)
        return;
    _hasSelection = YES;
    _selectedStyle = selected;
    self.accessibilityValue = P18LocalizedString(selected ? @"Selected" : @"Not Selected");
    self.accessibilityTraits =
        UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    [self updateSelectionColorsAnimated:animated];
}

- (void)updateSelectionColorsAnimated:(BOOL)animated {
    BOOL dark = self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    UIColor *color = dark ? UIColor.whiteColor : UIColor.blackColor;
    CAFilter *blend = [NSClassFromString(@"CAFilter") filterWithType:dark ? @"plusL" : @"plusD"];
    void (^update)(void) = ^{
        _selectionBorder.layer.borderColor = [color colorWithAlphaComponent:0.08].CGColor;
        _selectionBorder.layer.compositingFilter = blend;
        _selectionBorder.alpha = _selectedStyle ? 1.0 : 0.0;
        _titleLabel.layer.compositingFilter = blend;
        _titleLabel.textColor = color;
        _titleLabel.alpha = _selectedStyle ? 0.65 : 0.4;
    };
    if (animated && self.window) {
        [UIView animateWithDuration:0.3
                              delay:0.0
                            options:UIViewAnimationOptionBeginFromCurrentState |
                                    UIViewAnimationOptionAllowUserInteraction
                         animations:update
                         completion:nil];
    } else {
        update();
    }
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    if (!_highlightFilter)
        return;
    NSNumber *target = highlighted ? @0.2 : @0.0;
    CABasicAnimation *animation =
        [CABasicAnimation animationWithKeyPath:@"filters.selectionFilter.inputAmount"];
    animation.fromValue =
        [self.packageView.layer.presentationLayer valueForKeyPath:animation.keyPath]
            ?: [_highlightFilter valueForKey:@"inputAmount"];
    animation.toValue = target;
    animation.duration = 0.3;
    [_highlightFilter setValue:target forKey:@"inputAmount"];
    [self.packageView.layer addAnimation:animation forKey:animation.keyPath];
}

@end

@interface P18CustomizationViewController () <UIGestureRecognizerDelegate>
@property (nonatomic, strong, readwrite) P18HomeScreenConfiguration *configuration;
@property (nonatomic) CGSize iconSize;
@property (nonatomic) CGSize iconSpacing;
@property (nonatomic) UIEdgeInsets layoutInsets;
@property (nonatomic, strong) P18WallpaperDimButton *wallpaperDimButton;
@property (nonatomic, strong) UIBarButtonItem *tintSamplerButton;
@property (nonatomic, strong) P18IconSizeControl *iconSizeControl;
@property (nonatomic, strong) UIStackView *rootStackView;
@property (nonatomic, strong) UIView *bottomSpacer;
@property (nonatomic, strong) UIStackView *styleCardRow;
@property (nonatomic, strong) NSLayoutConstraint *styleCardRowHeightConstraint;
@property (nonatomic, copy) NSArray<P18StyleCard *> *styleCards;
@property (nonatomic, strong) UIView *tintControlsView;
@property (nonatomic, strong) P18TintSlider *hueSlider;
@property (nonatomic, strong) P18TintSlider *luminanceSlider;
@property (nonatomic, strong) P18HomeScreenTint *workingTint;
@property (nonatomic) CGFloat tintSliderMinimumLuminance;
@property (nonatomic) BOOL tintSliderInteractionActive;
@property (nonatomic) BOOL tintSliderRangeInitialized;
@property (nonatomic) P18HomeScreenStyle tintSliderRangeStyle;
- (void)invalidateCustomDetentsAnimated:(BOOL)animated;
- (void)updateStyleCardSpacing;
@end

@implementation P18CustomizationViewController

- (instancetype)initWithConfiguration:(P18HomeScreenConfiguration *)configuration
                             iconSize:(CGSize)iconSize {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _configuration = configuration;
        _iconSize = iconSize;
        _iconSpacing = CGSizeMake(P18StyleCardSpacing, P18StyleCardSpacing);
        _layoutInsets = UIEdgeInsetsMake(0.0, 16.0, 0.0, 16.0);
        _workingTint = configuration.tint;
        self.title = P18LocalizedString(@"Customize");
    }
    return self;
}

- (void)loadView {
    self.view = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemChromeMaterial]];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self buildContentView];

    self.wallpaperDimButton = [[P18WallpaperDimButton alloc] initWithFrame:CGRectZero];
    [self.wallpaperDimButton addTarget:self
                                action:@selector(toggleWallpaperDimming)
                      forControlEvents:UIControlEventTouchUpInside];
    if (self.wallpaperDimButton) {
        self.navigationItem.leftBarButtonItem =
            [[UIBarButtonItem alloc] initWithCustomView:self.wallpaperDimButton];
    }

    self.iconSizeControl = [[P18IconSizeControl alloc] initWithFrame:CGRectZero];
    [self.iconSizeControl addTarget:self
                             action:@selector(iconSizeChanged:)
                   forControlEvents:UIControlEventValueChanged];
    [self.iconSizeControl sizeToFit];
    self.navigationItem.titleView = self.iconSizeControl;

    self.tintSamplerButton =
        [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:@"eyedropper"]
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(requestTintSampler)];
    self.tintSamplerButton.tintColor = UIColor.labelColor;
    self.tintSamplerButton.accessibilityLabel = P18LocalizedString(@"Choose Tint Color");
    [self updateConfiguration:self.configuration];
}

- (void)buildContentView {
    UIView *contentView = [(UIVisualEffectView *)self.view contentView];
    self.rootStackView = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.rootStackView.translatesAutoresizingMaskIntoConstraints = NO;
    self.rootStackView.axis = UILayoutConstraintAxisVertical;
    self.rootStackView.alignment = UIStackViewAlignmentFill;
    self.rootStackView.distribution = UIStackViewDistributionFill;
    self.rootStackView.spacing = 0.0;
    [contentView addSubview:self.rootStackView];

    self.styleCardRow = [[UIStackView alloc] initWithFrame:CGRectZero];
    self.styleCardRow.translatesAutoresizingMaskIntoConstraints = NO;
    self.styleCardRow.axis = UILayoutConstraintAxisHorizontal;
    self.styleCardRow.alignment = UIStackViewAlignmentTop;
    self.styleCardRow.distribution = UIStackViewDistributionFillEqually;
    self.styleCardRow.spacing = P18StyleCardSpacing;
    [self.rootStackView addArrangedSubview:self.styleCardRow];
    NSMutableArray<P18StyleCard *> *cards = [NSMutableArray arrayWithCapacity:4];
    NSArray<NSString *> *titles = @[
        P18LocalizedString(@"Automatic"),
        P18LocalizedString(@"Dark"),
        P18LocalizedString(@"Light"),
        P18LocalizedString(@"Tinted"),
    ];
    CGSize artworkSize = CGSizeMake(self.iconSize.width > 0.0 ? self.iconSize.width : 54.0,
                                    self.iconSize.height > 0.0 ? self.iconSize.height : 54.0);
    for (NSInteger index = 0; index < 4; index++) {
        P18StyleCard *card = [[P18StyleCard alloc] initWithStyle:(P18HomeScreenStyle)index
                                                           title:titles[index]
                                                     artworkSize:artworkSize];
        [card addTarget:self
                      action:@selector(styleCardSelected:)
            forControlEvents:UIControlEventTouchUpInside];
        [self.styleCardRow addArrangedSubview:card];
        [cards addObject:card];
    }
    self.styleCards = cards;
    self.styleCardRowHeightConstraint = [self.styleCardRow.heightAnchor
        constraintGreaterThanOrEqualToConstant:artworkSize.height +
                                               [UIFontMetrics.defaultMetrics
                                                   scaledFontForFont:[UIFont systemFontOfSize:14.0]]
                                                   .lineHeight +
                                               7.0];
    self.styleCardRowHeightConstraint.active = YES;

    self.bottomSpacer = [[UIView alloc] initWithFrame:CGRectZero];
    self.bottomSpacer.translatesAutoresizingMaskIntoConstraints = NO;
    [self.bottomSpacer.heightAnchor constraintEqualToConstant:P18StyleBottomSpacing].active = YES;
    [self.rootStackView addArrangedSubview:self.bottomSpacer];

    self.tintControlsView = [[UIView alloc] initWithFrame:CGRectZero];
    self.tintControlsView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rootStackView addArrangedSubview:self.tintControlsView];
    [self.tintControlsView.heightAnchor constraintEqualToConstant:P18TintControlsHeight].active =
        YES;

    self.hueSlider = [[P18TintSlider alloc] initWithAccessibilityLabel:P18LocalizedString(@"Hue")];
    self.luminanceSlider =
        [[P18TintSlider alloc] initWithAccessibilityLabel:P18LocalizedString(@"Luminance")];
    self.hueSlider.sliderGestureRecognizer.delegate = self;
    self.luminanceSlider.sliderGestureRecognizer.delegate = self;
    [self.hueSlider addTarget:self
                       action:@selector(hueSliderChanged:)
             forControlEvents:UIControlEventValueChanged];
    [self.luminanceSlider addTarget:self
                             action:@selector(luminanceSliderChanged:)
                   forControlEvents:UIControlEventValueChanged];
    [self.hueSlider addTarget:self
                       action:@selector(beginTintSliderInteraction:)
             forControlEvents:UIControlEventEditingDidBegin];
    [self.luminanceSlider addTarget:self
                             action:@selector(beginTintSliderInteraction:)
                   forControlEvents:UIControlEventEditingDidBegin];
    UIControlEvents finishedEvents = UIControlEventEditingDidEnd;
    [self.hueSlider addTarget:self
                       action:@selector(tintSliderInteractionFinished:)
             forControlEvents:finishedEvents];
    [self.luminanceSlider addTarget:self
                             action:@selector(tintSliderInteractionFinished:)
                   forControlEvents:finishedEvents];
    [self.tintControlsView addSubview:self.hueSlider];
    [self.tintControlsView addSubview:self.luminanceSlider];
    [NSLayoutConstraint activateConstraints:@[
        [self.rootStackView.leadingAnchor
            constraintEqualToAnchor:self.view.safeAreaLayoutGuide.leadingAnchor],
        [self.rootStackView.trailingAnchor
            constraintEqualToAnchor:self.view.safeAreaLayoutGuide.trailingAnchor],
        [self.rootStackView.topAnchor
            constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor
                           constant:7.0],
        [self.hueSlider.leadingAnchor constraintEqualToAnchor:self.tintControlsView.leadingAnchor],
        [self.hueSlider.trailingAnchor
            constraintEqualToAnchor:self.tintControlsView.trailingAnchor],
        [self.hueSlider.topAnchor constraintEqualToAnchor:self.tintControlsView.topAnchor
                                                 constant:32.0],
        [self.hueSlider.heightAnchor constraintEqualToConstant:34.0],
        [self.luminanceSlider.leadingAnchor
            constraintEqualToAnchor:self.tintControlsView.leadingAnchor],
        [self.luminanceSlider.trailingAnchor
            constraintEqualToAnchor:self.tintControlsView.trailingAnchor],
        [self.luminanceSlider.topAnchor constraintEqualToAnchor:self.hueSlider.bottomAnchor
                                                       constant:22.0],
        [self.luminanceSlider.heightAnchor constraintEqualToConstant:34.0],
    ]];
    [self updateStyleCardSpacing];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (!self.isViewLoaded ||
        [previousTraitCollection.preferredContentSizeCategory
            isEqualToString:self.traitCollection.preferredContentSizeCategory]) {
        return;
    }
    UIFont *itemFont =
        [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:14.0]
                          compatibleWithTraitCollection:self.traitCollection];
    CGFloat artworkHeight = self.iconSize.height > 0.0 ? self.iconSize.height : 54.0;
    self.styleCardRowHeightConstraint.constant = artworkHeight + itemFont.lineHeight + 7.0;
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateStyleCardSpacing];
}

- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed || self.navigationController.isBeingDismissed ||
        !self.navigationController.presentingViewController) {
        [self.delegate customizationViewControllerDidDismiss:self];
    }
}

- (void)updateConfiguration:(P18HomeScreenConfiguration *)configuration {
    P18HomeScreenStyle previousStyle = self.configuration.style;
    self.configuration = configuration;
    if (!self.isViewLoaded) {
        return;
    }
    NSString *label = P18LocalizedString(configuration.isWallpaperDimmed ? @"Lighten Wallpaper"
                                                                         : @"Dim Wallpaper");
    NSString *value = P18LocalizedString(configuration.isWallpaperDimmed ? @"On" : @"Off");
    self.iconSizeControl.selectedSegmentIndex = configuration.usesLargeIcons ? 1 : 0;
    if (self.wallpaperDimButton) {
        [self.wallpaperDimButton setDimmed:configuration.isWallpaperDimmed
                                  animated:self.view.window != nil];
        self.wallpaperDimButton.accessibilityLabel = label;
        self.wallpaperDimButton.accessibilityValue = value;
    } else {
        NSString *symbol = configuration.isWallpaperDimmed ? @"sun.min.fill" : @"sun.max.fill";
        UIBarButtonItem *button =
            [[UIBarButtonItem alloc] initWithImage:[UIImage systemImageNamed:symbol]
                                             style:UIBarButtonItemStylePlain
                                            target:self
                                            action:@selector(toggleWallpaperDimming)];
        button.tintColor = UIColor.labelColor;
        button.accessibilityLabel = label;
        button.accessibilityValue = value;
        self.navigationItem.leftBarButtonItem = button;
    }

    for (P18StyleCard *card in self.styleCards) {
        [card setSelectedStyle:card.style == configuration.style animated:self.view.window != nil];
    }
    self.bottomSpacer.hidden = configuration.style == P18HomeScreenStyleTinted;
    self.tintControlsView.hidden = configuration.style != P18HomeScreenStyleTinted;
    [self updateTintControlsForTint:configuration.tint];
    [self updateTintSamplerButton];
    if (previousStyle != configuration.style) {
        [self invalidateCustomDetentsAnimated:self.view.window != nil];
    }
}

- (void)updateIconSize:(CGSize)iconSize
           iconSpacing:(CGSize)iconSpacing
          layoutInsets:(UIEdgeInsets)layoutInsets {
    self.iconSize = iconSize;
    self.iconSpacing = iconSpacing;
    self.layoutInsets = layoutInsets;
    if (!self.isViewLoaded) {
        return;
    }
    CGSize artworkSize = CGSizeMake(iconSize.width > 0.0 ? iconSize.width : 54.0,
                                    iconSize.height > 0.0 ? iconSize.height : 54.0);
    for (P18StyleCard *card in self.styleCards) {
        [card updateArtworkSize:artworkSize];
    }
    UIFont *itemFont =
        [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:14.0]
                          compatibleWithTraitCollection:self.traitCollection];
    self.styleCardRowHeightConstraint.constant = artworkSize.height + itemFont.lineHeight + 7.0;
    [self.view setNeedsLayout];
    [self updateStyleCardSpacing];
    [self invalidateCustomDetentsAnimated:self.view.window != nil];
}

- (void)updateStyleCardSpacing {
    if (!self.isViewLoaded || self.styleCardRow == nil) {
        return;
    }

    CGFloat spacing = self.iconSpacing.width;
    BOOL isPad = UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    self.rootStackView.layoutMarginsRelativeArrangement = YES;
    // Bottom spacing is already included by bottomSpacer or tintControlsView.
    self.rootStackView.layoutMargins =
        isPad ? UIEdgeInsetsMake(0.0, 31.0, 0.0, 31.0)
              : UIEdgeInsetsMake(0.0, self.layoutInsets.left, 0.0, self.layoutInsets.right);
    if (isPad) {
        // PosterUIFoundation uses the horizontal icon-spacing metric from
        // its Home Screen configuration in the iPad calculation.
        CGFloat width = CGRectGetWidth(self.view.bounds);
        if (width > 0.0 && spacing > 0.0) {
            spacing = (width - 62.0 - 4.0 * spacing) / 3.0;
        }
    }
    CGFloat scale = MAX(1.0, self.traitCollection.displayScale);
    spacing = round((isfinite(spacing) ? spacing : 0.0) * scale) / scale;
    spacing = MAX(0.0, spacing);
    // The outer stack already applies the native side insets. Applying them
    // again to the card row shrinks the artwork and double-counts the margins.
    self.styleCardRow.layoutMargins = UIEdgeInsetsZero;
    if (fabs(self.styleCardRow.spacing - spacing) > 0.01) {
        self.styleCardRow.spacing = spacing;
    }
}

- (void)invalidateCustomDetentsAnimated:(BOOL)animated {
    UISheetPresentationController *sheet = self.navigationController.sheetPresentationController;
    SEL invalidateSelector = NSSelectorFromString(@"invalidateDetents");
    if (![sheet respondsToSelector:invalidateSelector]) {
        return;
    }
    void (*invalidate)(id, SEL) = (void (*)(id, SEL))[sheet methodForSelector:invalidateSelector];
    void (^changes)(void) = ^{
        invalidate(sheet, invalidateSelector);
    };
    SEL animateSelector = NSSelectorFromString(@"animateChanges:");
    if (animated && [sheet respondsToSelector:animateSelector]) {
        void (*animateChanges)(id, SEL, void (^)(void)) =
            (void (*)(id, SEL, void (^)(void)))[sheet methodForSelector:animateSelector];
        animateChanges(sheet, animateSelector, changes);
    } else {
        changes();
    }
}

- (void)updateTintControlsForTint:(P18HomeScreenTint *)tint {
    BOOL changedTint = tint != self.workingTint;
    self.workingTint = tint;
    if ((!self.tintSliderInteractionActive && changedTint) || !self.tintSliderRangeInitialized ||
        self.tintSliderRangeStyle != self.configuration.style) {
        self.tintSliderMinimumLuminance = P18TintSliderMinimumLuminance(
            tint.baseVariationColor, tint.luminance, self.traitCollection);
        self.tintSliderRangeStyle = self.configuration.style;
        self.tintSliderRangeInitialized = YES;
    }
    UITraitCollection *traits = self.traitCollection;
    CGFloat hue = (tint.hueVariation + 1.0) * 0.5;
    CGFloat minLuminance = [self currentMinimumLuminance];
    CGFloat range = P18TintSliderMaximumLuminance() - minLuminance;
    if (!self.hueSlider.isTracking)
        self.hueSlider.value = hue;
    self.luminanceSlider.value = range > 0.0001 ? (tint.luminance - minLuminance) / range : 0.0;
    self.hueSlider.gradientColors = P18HueSliderColors(traits);

    [self updateLuminanceGradient];
    self.hueSlider.thumbColor = tint.color;
    self.luminanceSlider.thumbColor = tint.color;
}

- (void)updateTintSamplerButton {
    UIBarButtonItem *button =
        self.configuration.style == P18HomeScreenStyleTinted ? self.tintSamplerButton : nil;
    if (self.navigationItem.rightBarButtonItem != button)
        self.navigationItem.rightBarButtonItem = button;
}

- (void)toggleWallpaperDimming {
    [self.delegate customizationViewControllerDidToggleWallpaperDimming:self];
}

- (void)iconSizeChanged:(P18IconSizeControl *)control {
    [self.delegate customizationViewController:self
                           didSelectLargeIcons:control.selectedSegmentIndex == 1];
}

- (void)styleCardSelected:(P18StyleCard *)card {
    [self.delegate customizationViewController:self didSelectStyle:card.style];
}

- (void)hueSliderChanged:(P18TintSlider *)slider {
    [self beginTintSliderInteraction:slider];
    CGFloat oldMinimum = [self currentMinimumLuminance];
    CGFloat fraction = (self.workingTint.luminance - oldMinimum) / (1.0 - oldMinimum);
    P18HomeScreenTint *hueTint = [[self.workingTint copyWithHueVariation:slider.value * 2.0 - 1.0]
        copyWithSaturationOverride:nil];
    // The hue coordinator resets its own luminance before the luma coordinator
    // maps the old slider fraction into the new palette's range.
    self.tintSliderMinimumLuminance =
        P18TintSliderMinimumLuminance(hueTint.baseVariationColor, 0.0, self.traitCollection);
    CGFloat luminance =
        self.tintSliderMinimumLuminance + fraction * (1.0 - self.tintSliderMinimumLuminance);
    self.workingTint = [hueTint copyWithLuminance:luminance];
    [self updateLuminanceGradient];
    self.hueSlider.thumbColor = self.workingTint.color;
    self.luminanceSlider.thumbColor = self.workingTint.color;
    [self.delegate customizationViewController:self
                                 didChangeTint:self.workingTint
                           interactionFinished:NO];
}

- (void)luminanceSliderChanged:(P18TintSlider *)slider {
    [self beginTintSliderInteraction:slider];
    CGFloat minLuminance = self.tintSliderMinimumLuminance;
    CGFloat luminance =
        minLuminance + slider.value * (P18TintSliderMaximumLuminance() - minLuminance);
    self.workingTint = [self.workingTint copyWithLuminance:luminance];
    self.hueSlider.thumbColor = self.workingTint.color;
    self.luminanceSlider.thumbColor = self.workingTint.color;
    [self.delegate customizationViewController:self
                                 didChangeTint:self.workingTint
                           interactionFinished:NO];
}

- (void)updateLuminanceGradient {
    UIColor *baseColor = self.workingTint.baseVariationColor;
    UITraitCollection *traits = self.traitCollection;
    UIColor *minimumColor = P18TintColorForHSL(P18HueForColor(baseColor, traits),
                                               P18SaturationForColor(baseColor, traits),
                                               [self currentMinimumLuminance]);
    self.luminanceSlider.gradientColors = @[minimumColor, UIColor.whiteColor];
}

- (CGFloat)currentMinimumLuminance {
    return self.tintSliderRangeInitialized
               ? self.tintSliderMinimumLuminance
               : P18TintSliderMinimumLuminance(self.workingTint.baseVariationColor,
                                               self.workingTint.luminance, self.traitCollection);
}

- (void)beginTintSliderInteraction:(P18TintSlider *)slider {
    (void)slider;
    if (!self.tintSliderInteractionActive) {
        if (!self.tintSliderRangeInitialized) {
            self.tintSliderMinimumLuminance =
                P18TintSliderMinimumLuminance(self.workingTint.baseVariationColor,
                                              self.workingTint.luminance, self.traitCollection);
            self.tintSliderRangeStyle = self.configuration.style;
            self.tintSliderRangeInitialized = YES;
        }
        self.tintSliderInteractionActive = YES;
    }
}

- (void)tintSliderInteractionFinished:(P18TintSlider *)slider {
    (void)slider;
    [self beginTintSliderInteraction:slider];
    [self.delegate customizationViewController:self
                                 didChangeTint:self.workingTint
                           interactionFinished:YES];
    self.tintSliderInteractionActive = NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    (void)recognizer;
    (void)other;
    return NO;
}

- (BOOL)_gestureRecognizer:(UIGestureRecognizer *)recognizer
    canCancelGestureRecognizer:(UIGestureRecognizer *)other {
    (void)recognizer;
    (void)other;
    return YES;
}

- (BOOL)_gestureRecognizer:(UIGestureRecognizer *)recognizer
    canBeCancelledByGestureRecognizer:(UIGestureRecognizer *)other {
    (void)recognizer;
    (void)other;
    return NO;
}

- (void)requestTintSampler {
    [self.delegate customizationViewControllerDidRequestTintSampler:self];
}

- (CGFloat)desiredDetent {
    UIFont *itemFont =
        [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:14.0]
                          compatibleWithTraitCollection:self.traitCollection];
    CGFloat artworkHeight = self.iconSize.height > 0.0 ? self.iconSize.height : 54.0;
    CGFloat itemHeight = artworkHeight + itemFont.lineHeight + 7.0;
    CGFloat height =
        itemHeight + (self.configuration.style == P18HomeScreenStyleTinted ? P18TintControlsHeight
                                                                           : P18StyleBottomSpacing);
    // PosterUIFoundation reserves this space on home-button phones.
    Class platformClass = NSClassFromString(@"BSPlatform");
    BSPlatform *platform = [platformClass respondsToSelector:@selector(sharedInstance)]
                               ? [platformClass sharedInstance]
                               : nil;
    if ([platform respondsToSelector:@selector(deviceClass)] &&
        [platform respondsToSelector:@selector(homeButtonType)] && platform.deviceClass == 0 &&
        platform.homeButtonType != 2) {
        height += 33.0;
    }
    if (self.navigationController) {
        height += 44.0;
    }
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        height += 22.0;
    }
    return height;
}

@end
