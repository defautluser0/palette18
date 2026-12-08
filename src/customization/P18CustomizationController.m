#import "P18CustomizationController.h"
#import "P18HomeScreenConfiguration.h"
#import "P18HomeScreenTint.h"
#import "P18TweakPreferences.h"
#import "P18WallpaperProfile.h"
#import "../private/SpringBoardHome.h"
#import "../private/IconRendering.h"
#import "../private/UIKit.h"
#import "../springboard/P18WallpaperDimming.h"
#import "../springboard/layout/P18IconSize.h"
#import "../springboard/icons/P18IconAppearance.h"
#import "../ui/P18CustomizationViewController.h"
#import "../ui/P18ColorSampler.h"

#import <objc/runtime.h>
#import <math.h>
#import <dlfcn.h>

static char P18CustomizationControllerKey;

static NSUserDefaults *P18CustomizationDefaults(void) {
    static NSUserDefaults *defaults;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        defaults = [[NSUserDefaults alloc] initWithSuiteName:@"moe.sayaome.palette18"];
    });
    return defaults;
}

static NSHashTable<P18CustomizationController *> *P18Controllers(void) {
    static NSHashTable *controllers;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        controllers = [NSHashTable weakObjectsHashTable];
    });
    return controllers;
}

static P18HomeScreenTint *P18TintFromSavedAppearance(NSDictionary *saved) {
    if (![saved isKindOfClass:NSDictionary.class]) {
        return P18HomeScreenTint.defaultTint;
    }
    NSDictionary *tintState =
        [saved[@"Tint"] isKindOfClass:NSDictionary.class] ? saved[@"Tint"] : nil;
    NSNumber *hueVariation = [tintState[@"HueVariation"] isKindOfClass:NSNumber.class]
                                 ? tintState[@"HueVariation"]
                                 : nil;
    NSNumber *luminance =
        [tintState[@"Luminance"] isKindOfClass:NSNumber.class] ? tintState[@"Luminance"] : nil;
    if (!hueVariation || !luminance) {
        return P18HomeScreenTint.defaultTint;
    }

    NSNumber *hue = [tintState[@"Hue"] isKindOfClass:NSNumber.class] ? tintState[@"Hue"] : nil;
    NSNumber *saturation =
        [tintState[@"Saturation"] isKindOfClass:NSNumber.class] ? tintState[@"Saturation"] : nil;
    if (hue && saturation) {
        return [[P18HomeScreenTint alloc] initWithHue:hue.doubleValue
                                           saturation:saturation.doubleValue
                                            luminance:luminance.doubleValue];
    }

    return [[P18HomeScreenTint alloc] initWithHueVariation:hueVariation.doubleValue
                                        saturationOverride:saturation
                                                 luminance:luminance.doubleValue];
}

static P18HomeScreenConfiguration *P18ConfigurationFromSavedAppearance(NSDictionary *saved,
                                                                       BOOL largeIcons) {
    NSDictionary *appearance = [saved isKindOfClass:NSDictionary.class] ? saved : nil;
    NSNumber *dimmed = [appearance[@"WallpaperDimmed"] isKindOfClass:NSNumber.class]
                           ? appearance[@"WallpaperDimmed"]
                           : nil;
    NSNumber *style =
        [appearance[@"Style"] isKindOfClass:NSNumber.class] ? appearance[@"Style"] : nil;
    return [[P18HomeScreenConfiguration alloc]
        initWithWallpaperDimmed:dimmed.boolValue
                 usesLargeIcons:largeIcons
                          style:style ? style.integerValue : P18HomeScreenStyleAutomatic
                           tint:P18TintFromSavedAppearance(appearance)];
}

static NSMutableDictionary *
P18SavedAppearanceByUpdatingConfiguration(NSDictionary *savedAppearance,
                                          P18HomeScreenConfiguration *configuration) {
    NSMutableDictionary *appearance = [savedAppearance isKindOfClass:NSDictionary.class]
                                          ? [savedAppearance mutableCopy]
                                          : [NSMutableDictionary dictionary];
    NSDictionary *savedTint =
        [appearance[@"Tint"] isKindOfClass:NSDictionary.class] ? appearance[@"Tint"] : nil;
    NSMutableDictionary *tintValues =
        savedTint ? [savedTint mutableCopy] : [NSMutableDictionary dictionary];
    P18HomeScreenTint *tint = configuration.tint;
    tintValues[@"Hue"] = @(tint.hue);
    tintValues[@"HueVariation"] = @(tint.hueVariation);
    tintValues[@"Luminance"] = @(tint.luminance);
    if (tint.saturationOverride) {
        tintValues[@"Saturation"] = tint.saturationOverride;
    } else {
        [tintValues removeObjectForKey:@"Saturation"];
    }
    appearance[@"Style"] = @(configuration.style);
    appearance[@"Tint"] = tintValues;
    appearance[@"WallpaperDimmed"] = @(configuration.isWallpaperDimmed);
    return appearance;
}

@interface P18CustomizationController () <P18CustomizationViewControllerDelegate>
@property (nonatomic, weak) SBHIconManager *iconManager;
@property (nonatomic, weak) SBRootFolderController *rootController;
@property (nonatomic, weak) P18CustomizationViewController *picker;
@property (nonatomic, strong) UIView *sheetAnchor;
@property (nonatomic, strong) NSUserDefaults *defaults;
@property (nonatomic, copy) NSString *wallpaperIdentifier;
@property (nonatomic, strong, readwrite) P18HomeScreenConfiguration *configuration;
@property (nonatomic) BOOL automaticWallpaperDimmingEnabled;
@property (nonatomic) UIUserInterfaceStyle overriddenDimmingTheme;
@property (nonatomic) BOOL samplingColor;
@property (nonatomic, strong) P18ColorSampler *colorSampler;
@property (nonatomic, weak) UIView *samplingContentView;
@property (nonatomic) CGFloat samplingContentAlpha;
@property (nonatomic) BOOL hasAppliedAppearanceToRoot;
- (void)refreshWallpaperConfigurationUpdatingSize:(BOOL)updateSize
                                   layoutAnimated:(BOOL)layoutAnimated
                               appearanceAnimated:(BOOL)appearanceAnimated;
@end

@implementation P18CustomizationController

+ (instancetype)controllerForIconManager:(SBHIconManager *)manager {
    if (!manager) {
        return nil;
    }
    P18CustomizationController *controller =
        objc_getAssociatedObject(manager, &P18CustomizationControllerKey);
    if (!controller) {
        static dispatch_once_t onceToken;
        dispatch_once(&onceToken, ^{
            P18ObserveAutomaticWallpaperDimmingPreference(^{
                BOOL enabled = P18AutomaticWallpaperDimmingIsEnabled();
                for (P18CustomizationController *candidate in P18Controllers().allObjects) {
                    if (candidate.automaticWallpaperDimmingEnabled == enabled)
                        continue;
                    candidate.automaticWallpaperDimmingEnabled = enabled;
                    candidate.overriddenDimmingTheme = UIUserInterfaceStyleUnspecified;
                    if (candidate.configuration &&
                        candidate.configuration.style == P18HomeScreenStyleAutomatic)
                        [candidate updateWallpaperDimmingAnimated:YES];
                }
            });
        });
        controller = [[self alloc] init];
        controller.automaticWallpaperDimmingEnabled = P18AutomaticWallpaperDimmingIsEnabled();
        controller.iconManager = manager;
        controller.defaults = P18CustomizationDefaults();
        objc_setAssociatedObject(manager, &P18CustomizationControllerKey, controller,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [P18Controllers() addObject:controller];
    }
    return controller;
}

+ (instancetype)controllerForRootFolderController:(SBRootFolderController *)root {
    id manager = root.folderDelegate;
    Class managerClass = NSClassFromString(@"SBHIconManager");
    if (!managerClass || ![manager isKindOfClass:managerClass]) {
        return nil;
    }
    return [self controllerForIconManager:manager];
}

+ (instancetype)controllerForWindowScene:(UIWindowScene *)scene {
    for (P18CustomizationController *controller in P18Controllers().allObjects) {
        UIWindowScene *candidate = controller.rootController.viewIfLoaded.window.windowScene;
        if (candidate == scene || (!scene && candidate)) {
            return controller;
        }
    }
    return nil;
}

+ (void)wallpaperDidChange {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{
            [self wallpaperDidChange];
        });
        return;
    }
    for (P18CustomizationController *controller in P18Controllers().allObjects) {
        [controller refreshWallpaperConfiguration];
    }
}

+ (BOOL)usesLargeIcons {
    return [P18CustomizationDefaults() boolForKey:@"UseLargeIcons"];
}

- (void)attachToRootFolderController:(SBRootFolderController *)controller {
    BOOL rootChanged = self.rootController != controller;
    self.rootController = controller;
    if (rootChanged)
        self.hasAppliedAppearanceToRoot = NO;
    if (controller &&
        (rootChanged || (!self.hasAppliedAppearanceToRoot && controller.folderViewIfLoaded))) {
        // A manager can attach before viewDidLoad. Keep that state pending for the lifecycle retry.
        self.hasAppliedAppearanceToRoot = controller.folderViewIfLoaded != nil;
        [self refreshWallpaperConfigurationUpdatingSize:YES
                                         layoutAnimated:NO
                                     appearanceAnimated:NO];
    }
}

- (void)systemAppearanceDidChangeForRootFolderController:(SBRootFolderController *)controller {
    if (!controller)
        return;
    self.rootController = controller;
    self.hasAppliedAppearanceToRoot = controller.folderViewIfLoaded != nil;
    [self refreshWallpaperConfigurationUpdatingSize:YES layoutAnimated:YES appearanceAnimated:YES];
}

- (void)refreshWallpaperConfiguration {
    [self refreshWallpaperConfigurationUpdatingSize:NO layoutAnimated:NO appearanceAnimated:NO];
}

- (UIUserInterfaceStyle)automaticDimmingTheme {
    if (!self.automaticWallpaperDimmingEnabled || !self.configuration ||
        self.configuration.style != P18HomeScreenStyleAutomatic)
        return UIUserInterfaceStyleUnspecified;
    return self.rootController.traitCollection.userInterfaceStyle;
}

- (BOOL)isWallpaperDimmed {
    if (self.samplingColor)
        return NO;
    UIUserInterfaceStyle theme = self.automaticDimmingTheme;
    if (theme == UIUserInterfaceStyleUnspecified)
        return self.configuration.isWallpaperDimmed;
    BOOL followsDark = theme == UIUserInterfaceStyleDark;
    return self.overriddenDimmingTheme == theme ? !followsDark : followsDark;
}

- (P18HomeScreenConfiguration *)pickerConfiguration {
    P18HomeScreenConfiguration *saved = self.configuration;
    BOOL dimmed = self.isWallpaperDimmed;
    if (dimmed == saved.isWallpaperDimmed)
        return saved;
    return [[P18HomeScreenConfiguration alloc] initWithWallpaperDimmed:dimmed
                                                        usesLargeIcons:saved.usesLargeIcons
                                                                 style:saved.style
                                                                  tint:saved.tint];
}

- (void)updateWallpaperDimmingAnimated:(BOOL)animated {
    BOOL dimmed = self.isWallpaperDimmed;
    if (self.picker && self.picker.configuration.isWallpaperDimmed != dimmed)
        [self.picker updateConfiguration:self.pickerConfiguration];
    P18ApplyWallpaperDimming(dimmed, self.rootController.viewIfLoaded.window.windowScene, animated);
}

- (void)refreshWallpaperConfigurationUpdatingSize:(BOOL)updateSize
                                   layoutAnimated:(BOOL)layoutAnimated
                               appearanceAnimated:(BOOL)appearanceAnimated {
    NSString *nativeIdentifier = P18CurrentWallpaperIdentifier();
    NSString *identifier = self.wallpaperIdentifier;
    if (nativeIdentifier || !identifier)
        identifier = P18WallpaperProfileIdentifier(self.defaults, nativeIdentifier);
    BOOL largeIcons = [self.class usesLargeIcons];
    P18HomeScreenConfiguration *previous = self.configuration;
    if (!previous || (identifier && ![identifier isEqualToString:self.wallpaperIdentifier])) {
        [self.colorSampler dismiss];
        // Only an open picker can have an unfinished edit for the outgoing wallpaper.
        if (self.picker && self.wallpaperIdentifier)
            [self persistAppearance];
        self.wallpaperIdentifier = identifier;
        self.overriddenDimmingTheme = UIUserInterfaceStyleUnspecified;
        NSDictionary *profiles = [self.defaults dictionaryForKey:@"WallpaperConfigurations"];
        NSDictionary *saved = identifier ? profiles[identifier] : nil;
        self.configuration = P18ConfigurationFromSavedAppearance(saved, largeIcons);
    } else if (self.configuration.usesLargeIcons != largeIcons) {
        self.configuration = [[P18HomeScreenConfiguration alloc]
            initWithWallpaperDimmed:self.configuration.isWallpaperDimmed
                     usesLargeIcons:largeIcons
                              style:self.configuration.style
                               tint:self.configuration.tint];
    }
    if (self.overriddenDimmingTheme != self.automaticDimmingTheme)
        self.overriddenDimmingTheme = UIUserInterfaceStyleUnspecified;
    if (self.picker && previous != self.configuration)
        [self.picker updateConfiguration:self.pickerConfiguration];
    [self updateWallpaperDimmingAnimated:appearanceAnimated];
    if (updateSize && P18IconSizeNeedsUpdate(self.iconManager, largeIcons)) {
        P18ApplyIconAppearanceWithLayoutUpdate(
            self.iconManager, self.configuration, self.rootController, appearanceAnimated, ^{
                P18ApplyIconSize(self.iconManager, largeIcons, layoutAnimated);
            });
    } else {
        P18ApplyIconAppearance(self.iconManager, self.configuration, self.rootController,
                               appearanceAnimated);
    }
}

- (void)persistAppearance {
    if (!self.wallpaperIdentifier || !self.configuration)
        return;
    NSMutableDictionary *all =
        [[self.defaults dictionaryForKey:@"WallpaperConfigurations"] mutableCopy]
            ?: [NSMutableDictionary dictionary];
    all[self.wallpaperIdentifier] = P18SavedAppearanceByUpdatingConfiguration(
        all[self.wallpaperIdentifier], self.configuration);
    [self.defaults setObject:all forKey:@"WallpaperConfigurations"];
}

- (void)updatePickerMetrics {
    // iOS 18 builds the preview metrics from layout options 0 even in Large.
    SBHDefaultIconListLayoutProvider *provider =
        [[NSClassFromString(@"SBHDefaultIconListLayoutProvider") alloc]
            initWithScreenType:self.iconManager.listLayoutProvider.screenType
                 layoutOptions:0];
    SBIconListGridLayout *layout = [provider layoutForIconLocation:@"SBIconLocationRoot"];
    typedef CGSize (*SpacingFunction)(SBIconListGridLayout *, UIInterfaceOrientation);
    SpacingFunction spacingFunction =
        (SpacingFunction)dlsym(RTLD_DEFAULT, "SBHIconListLayoutListIconSpacing");
    UIInterfaceOrientation orientation =
        self.rootController.viewIfLoaded.window.windowScene.interfaceOrientation;
    if (orientation == UIInterfaceOrientationUnknown)
        orientation = UIInterfaceOrientationPortrait;
    CGSize spacing = spacingFunction ? spacingFunction(layout, orientation) : CGSizeZero;
    UIEdgeInsets insets = [layout respondsToSelector:@selector(layoutInsetsForOrientation:)]
                              ? [layout layoutInsetsForOrientation:orientation]
                              : layout.layoutConfiguration.portraitLayoutInsets;
    [self.picker updateIconSize:layout.layoutConfiguration.iconImageInfo.size
                    iconSpacing:spacing
                   layoutInsets:insets];
}

- (void)presentCustomization {
    SBRootFolderController *root = self.rootController;
    if (!root.viewIfLoaded.window || root.presentedViewController) {
        return;
    }
    [self refreshWallpaperConfiguration];
    if (self.configuration.style != P18HomeScreenStyleTinted) {
        UIColor *suggestion = P18SuggestedWallpaperTintColor(root.viewIfLoaded.window.windowScene)
                                  ?: UIColor.orangeColor;
        self.configuration = [[P18HomeScreenConfiguration alloc]
            initWithWallpaperDimmed:self.configuration.isWallpaperDimmed
                     usesLargeIcons:self.configuration.usesLargeIcons
                              style:self.configuration.style
                               tint:[[P18HomeScreenTint alloc] initWithColor:suggestion]];
        P18ApplyIconAppearance(self.iconManager, self.configuration, root, NO);
    }
    [self.sheetAnchor removeFromSuperview];
    self.sheetAnchor = nil;
    CGSize iconSize = P18SmallIconSize(self.iconManager);
    P18CustomizationViewController *picker =
        [[P18CustomizationViewController alloc] initWithConfiguration:self.pickerConfiguration
                                                             iconSize:iconSize];
    picker.delegate = self;
    UINavigationController *navigation =
        [[UINavigationController alloc] initWithRootViewController:picker];
    navigation.modalPresentationStyle = UIModalPresentationFormSheet;
    UINavigationBarAppearance *appearance = [[UINavigationBarAppearance alloc] init];
    [appearance configureWithTransparentBackground];
    navigation.navigationBar.standardAppearance = appearance;
    navigation.navigationBar.scrollEdgeAppearance = appearance;
    navigation.navigationBar.compactAppearance = appearance;

    UISheetPresentationController *sheet = navigation.sheetPresentationController;
    NSString *detentIdentifier = @"moe.sayaome.palette18.customization";
    self.picker = picker;
    [self updatePickerMetrics];
    P18PrepareIconAppearances(self.iconManager);
    __weak typeof(self) weakSelf = self;
    CGFloat (^resolveHeight)(CGFloat) = ^CGFloat(CGFloat maximumHeight) {
        P18CustomizationController *controller = weakSelf;
        CGFloat height = [controller.picker desiredDetent];
        return controller.samplingColor ? -height : MIN(height, maximumHeight);
    };
    if (@available(iOS 16.0, *)) {
        sheet.detents = @[[UISheetPresentationControllerDetent
            customDetentWithIdentifier:detentIdentifier
                              resolver:^CGFloat(
                                  id<UISheetPresentationControllerDetentResolutionContext>
                                      context) {
                                  return resolveHeight(context.maximumDetentValue);
                              }]];
    } else if ([UISheetPresentationControllerDetent
                   respondsToSelector:@selector(_detentWithIdentifier:resolutionContextBlock:)]) {
        sheet.detents = @[[UISheetPresentationControllerDetent
             _detentWithIdentifier:detentIdentifier
            resolutionContextBlock:^CGFloat(
                id<_UISheetPresentationControllerDetentResolutionContext> context) {
                return resolveHeight(CGRectGetHeight(context._fullHeightPresentedViewFrame));
            }]];
    }
    BOOL pad = root.traitCollection.userInterfaceIdiom == UIUserInterfaceIdiomPad;
    sheet.preferredCornerRadius = pad ? 35.0 : 30.0;
    if ([sheet respondsToSelector:@selector(_setShouldDismissWhenTappedOutside:)]) {
        [sheet _setShouldDismissWhenTappedOutside:YES];
    }
    if (pad && [sheet respondsToSelector:@selector(setSourceView:)]) {
        UIView *content = root.contentView;
        CGFloat scale = MAX(1.0, content.traitCollection.displayScale);
        CGFloat x = round((CGRectGetWidth(content.bounds) - 500.0) * 0.5 * scale) / scale;
        UIView *anchor = [[UIView alloc]
            initWithFrame:CGRectMake(x, CGRectGetMaxY(content.bounds) - 20.0, 500.0, 20.0)];
        anchor.userInteractionEnabled = NO;
        anchor.autoresizingMask = UIViewAutoresizingFlexibleTopMargin |
                                  UIViewAutoresizingFlexibleLeftMargin |
                                  UIViewAutoresizingFlexibleRightMargin;
        [content addSubview:anchor];
        self.sheetAnchor = anchor;
        sheet.sourceView = anchor;
        sheet.overrideTraitCollection =
            [UITraitCollection traitCollectionWithTraitsFromCollections:@[
                [UITraitCollection
                    traitCollectionWithHorizontalSizeClass:UIUserInterfaceSizeClassCompact],
                [UITraitCollection
                    traitCollectionWithVerticalSizeClass:UIUserInterfaceSizeClassCompact]
            ]];
        navigation.preferredContentSize = CGSizeMake(500.0, [picker desiredDetent]);
        sheet.prefersEdgeAttachedInCompactHeight = YES;
        sheet.widthFollowsPreferredContentSizeWhenEdgeAttached = YES;
    }
    [root presentViewController:navigation animated:YES completion:nil];
    // iOS 18 exits icon editing after presenting its customization sheet.
    self.iconManager.editing = NO;
}

- (void)customizationViewControllerDidToggleWallpaperDimming:
    (P18CustomizationViewController *)controller {
    [self refreshWallpaperConfiguration];
    UIUserInterfaceStyle theme = self.automaticDimmingTheme;
    if (theme != UIUserInterfaceStyleUnspecified) {
        // A sun-button override in Automatic lasts until the system appearance changes.
        self.overriddenDimmingTheme =
            self.overriddenDimmingTheme == theme ? UIUserInterfaceStyleUnspecified : theme;
    } else {
        self.configuration = [[P18HomeScreenConfiguration alloc]
            initWithWallpaperDimmed:!self.configuration.isWallpaperDimmed
                     usesLargeIcons:self.configuration.usesLargeIcons
                              style:self.configuration.style
                               tint:self.configuration.tint];
        [self persistAppearance];
    }
    [self updateWallpaperDimmingAnimated:YES];
}

- (void)customizationViewController:(P18CustomizationViewController *)controller
                didSelectLargeIcons:(BOOL)largeIcons {
    (void)controller;
    if (self.configuration.usesLargeIcons == largeIcons) {
        return;
    }
    // Icon size is shared across wallpaper profiles.
    [self.defaults setBool:largeIcons forKey:@"UseLargeIcons"];
    for (P18CustomizationController *candidate in P18Controllers().allObjects) {
        [candidate refreshWallpaperConfigurationUpdatingSize:YES
                                              layoutAnimated:YES
                                          appearanceAnimated:NO];
        [candidate updatePickerMetrics];
    }
}

- (void)customizationViewControllerDidDismiss:(P18CustomizationViewController *)controller {
    if (controller != self.picker) {
        return;
    }
    [self.colorSampler dismiss];
    [self persistAppearance];
    [self.sheetAnchor removeFromSuperview];
    self.sheetAnchor = nil;
    self.picker = nil;
}

- (void)customizationViewController:(P18CustomizationViewController *)controller
                     didSelectStyle:(P18HomeScreenStyle)style {
    if (self.configuration.style == style)
        return;
    self.overriddenDimmingTheme = UIUserInterfaceStyleUnspecified;
    BOOL dimmed = style == P18HomeScreenStyleDark || style == P18HomeScreenStyleTinted;
    self.configuration = [[P18HomeScreenConfiguration alloc]
        initWithWallpaperDimmed:dimmed
                 usesLargeIcons:self.configuration.usesLargeIcons
                          style:style
                           tint:self.configuration.tint];
    [self persistAppearance];
    [controller updateConfiguration:self.pickerConfiguration];
    [self updateWallpaperDimmingAnimated:YES];
    P18ApplyIconAppearance(self.iconManager, self.configuration, self.rootController, YES);
}

- (void)customizationViewController:(P18CustomizationViewController *)controller
                      didChangeTint:(P18HomeScreenTint *)tint
                interactionFinished:(BOOL)finished {
    self.configuration = [[P18HomeScreenConfiguration alloc]
        initWithWallpaperDimmed:self.configuration.isWallpaperDimmed
                 usesLargeIcons:self.configuration.usesLargeIcons
                          style:self.configuration.style
                           tint:tint];
    if (finished)
        [self persistAppearance];
    [controller updateConfiguration:self.pickerConfiguration];
    P18ApplyIconTint(self.iconManager, self.configuration, self.rootController, finished);
}

- (void)customizationViewControllerDidRequestTintSampler:
    (P18CustomizationViewController *)controller {
    if (self.samplingColor || controller != self.picker ||
        self.configuration.style != P18HomeScreenStyleTinted)
        return;
    self.samplingColor = YES;
    UIViewController *home = self.iconManager.rootViewController;
    UIView *content = [home respondsToSelector:@selector(contentView)]
                          ? [(id)home contentView]
                          : self.rootController.contentView;
    self.samplingContentView = content;
    self.samplingContentAlpha = content.alpha;
    NSString *wallpaper = self.wallpaperIdentifier;
    UISheetPresentationController *sheet =
        controller.navigationController.sheetPresentationController;
    [sheet animateChanges:^{
        [controller invalidateCustomDetentsAnimated:NO];
        content.alpha = 0.0;
    }];
    P18ApplyWallpaperDimming(NO, self.rootController.viewIfLoaded.window.windowScene, YES);
    __weak typeof(self) weakSelf = self;
    P18ColorSampler *sampler = [P18ColorSampler
        presentFromViewController:controller
                       completion:^(UIColor *color) {
                           P18CustomizationController *owner = weakSelf;
                           if (!owner)
                               return;
                           [owner finishColorSampling];
                           if (color && [owner.wallpaperIdentifier isEqualToString:wallpaper]) {
                               P18HomeScreenTint *tint =
                                   [[P18HomeScreenTint alloc] initWithSampledColor:color];
                               [owner customizationViewController:owner.picker
                                                    didChangeTint:tint
                                              interactionFinished:YES];
                           }
                       }];
    if (!sampler) {
        [self finishColorSampling];
    } else if (self.samplingColor) {
        self.colorSampler = sampler;
    }
}

- (void)finishColorSampling {
    if (!self.samplingColor)
        return;
    self.samplingColor = NO;
    self.colorSampler = nil;
    UIView *content = self.samplingContentView;
    CGFloat alpha = self.samplingContentAlpha;
    self.samplingContentView = nil;
    UINavigationController *navigation = self.picker.navigationController;
    UISheetPresentationController *sheet = navigation.sheetPresentationController;
    if (navigation.presentingViewController && !navigation.isBeingDismissed) {
        [sheet animateChanges:^{
            [self.picker invalidateCustomDetentsAnimated:NO];
            content.alpha = alpha;
        }];
    } else {
        content.alpha = alpha;
    }
    [self updateWallpaperDimmingAnimated:YES];
}

@end
