#import "P18WallpaperDimming.h"
#import "../private/PaperBoardUI.h"
#import "../private/SpringBoard.h"

#import <objc/message.h>
#import <objc/runtime.h>

static char P18DimViewKey;

static NSHashTable<PBUIPosterHomeViewController *> *P18HomePosters(void) {
    static NSHashTable *posters;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        posters = [NSHashTable weakObjectsHashTable];
    });
    return posters;
}

static id P18PosterObjectForSelector(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector]) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static SBWallpaperController *P18NativeWallpaperController(void) {
    Class controllerClass = NSClassFromString(@"SBWallpaperController");
    return [controllerClass respondsToSelector:@selector(sharedInstance)]
               ? [controllerClass sharedInstance]
               : nil;
}

static NSString *P18ImageWallpaperIdentifier(SBWallpaperController *controller) {
    PBUIWallpaperConfiguration *home =
        controller.wallpaperConfigurationManager.homeScreenWallpaperConfiguration;
    if (!home)
        return nil;
    NSData *hash = home.wallpaperImageHashData;
    return hash.length ? [@"image/" stringByAppendingString:[hash base64EncodedStringWithOptions:0]]
                       : @"legacy";
}

NSString *P18CurrentWallpaperIdentifier(void) {
    SBWallpaperController *controller = P18NativeWallpaperController();
    if (![controller respondsToSelector:@selector(activeVariant)] &&
        [controller respondsToSelector:@selector(variant)]) {
        return P18ImageWallpaperIdentifier(controller);
    }
    for (NSString *name in
         @[@"_activeHomeScreenPosterConfiguration", @"_activeLockScreenPosterConfiguration"]) {
        Ivar ivar = class_getInstanceVariable(controller.class, name.UTF8String);
        PRSPosterConfiguration *poster = ivar ? object_getIvar(controller, ivar) : nil;
        if ([poster respondsToSelector:@selector(serverUUID)]) {
            id identifier = [poster serverUUID];
            NSString *value =
                [identifier isKindOfClass:NSUUID.class] ? [identifier UUIDString] : identifier;
            if ([value isKindOfClass:NSString.class] && value.length > 0) {
                return [@"poster/" stringByAppendingString:value];
            }
        }
    }
    // A poster presenter can start with empty poster slots and old image data in the manager.
    // Only the legacy presenters own the image-based and unkeyed wallpaper profiles.
    Ivar rootIvar = class_getInstanceVariable(controller.class, "_rootWallpaperViewController");
    id presenter = rootIvar ? object_getIvar(controller, rootIvar) : nil;
    if (![presenter isMemberOfClass:NSClassFromString(@"PBUIWallpaperViewController")] &&
        ![presenter isMemberOfClass:NSClassFromString(@"PBUIWallpaperRemoteViewController")])
        return nil;
    return P18ImageWallpaperIdentifier(controller);
}

static void P18SetDimOpacity(UIView *host, CGFloat opacity, BOOL animated) {
    if (!host) {
        return;
    }
    UIView *dimView = objc_getAssociatedObject(host, &P18DimViewKey);
    if (!dimView && opacity == 0.0) {
        return;
    }
    if (!dimView) {
        dimView = [[UIView alloc] initWithFrame:host.bounds];
        dimView.backgroundColor = UIColor.blackColor;
        dimView.userInteractionEnabled = NO;
        dimView.accessibilityElementsHidden = YES;
        dimView.autoresizingMask =
            UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        dimView.alpha = 0.0;
        [host addSubview:dimView];
        objc_setAssociatedObject(host, &P18DimViewKey, dimView, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!CGRectEqualToRect(dimView.frame, host.bounds)) {
        dimView.frame = host.bounds;
    }
    if (host.subviews.lastObject != dimView) {
        [host bringSubviewToFront:dimView];
    }
    if (dimView.alpha == opacity) {
        return;
    }

    CALayer *presentation = dimView.layer.presentationLayer;
    CGFloat previousOpacity = presentation ? presentation.opacity : dimView.alpha;
    [dimView.layer removeAnimationForKey:@"P18WallpaperDimming"];
    [UIView performWithoutAnimation:^{
        dimView.alpha = opacity;
    }];
    if (animated) {
        // The opacity spring used by iOS 18's Home Screen wallpaper dimming.
        CASpringAnimation *animation = [CASpringAnimation animationWithKeyPath:@"opacity"];
        animation.fromValue = @(previousOpacity);
        animation.toValue = @(opacity);
        animation.mass = 1.0;
        animation.stiffness = 343.985;
        animation.damping = 37.0937;
        animation.duration = 0.3388;
        [dimView.layer addAnimation:animation forKey:@"P18WallpaperDimming"];
    }
}

void P18RegisterHomePoster(PBUIPosterHomeViewController *controller) {
    [P18HomePosters() addObject:controller];
}

void P18ApplyHomePosterDimming(PBUIPosterHomeViewController *controller, BOOL dimmed,
                               BOOL animated) {
    CGFloat progress = MIN(1.0, MAX(0.0, [controller unlockProgress]));
    P18SetDimOpacity(controller.viewIfLoaded, dimmed ? progress * 0.4 : 0.0, animated);
}

void P18ApplyWallpaperDimming(BOOL dimmed, UIWindowScene *scene, BOOL animated) {
    for (PBUIPosterHomeViewController *poster in P18HomePosters().allObjects) {
        UIWindowScene *posterScene = poster.viewIfLoaded.window.windowScene;
        if (posterScene && scene && posterScene != scene) {
            continue;
        }
        P18ApplyHomePosterDimming(poster, dimmed, animated);
    }

    SBWallpaperController *controller = P18NativeWallpaperController();
    UIView *legacyView = [controller _wallpaperViewForVariant:1];
    if (![controller respondsToSelector:@selector(activeVariant)] &&
        [controller respondsToSelector:@selector(variant)]) {
        Class wallpaperViewClass = NSClassFromString(@"SBFWallpaperView");
        if ([legacyView isKindOfClass:wallpaperViewClass]) {
            P18SetDimOpacity(legacyView, dimmed && controller.variant == 1 ? 0.4 : 0.0, animated);
        }
        return;
    }
    Class legacyClass = NSClassFromString(@"PBUIWallpaperView");
    if (!legacyClass || ![legacyView isKindOfClass:legacyClass]) {
        return;
    }
    // Modern posters may be hosted inside a legacy wallpaper container.
    for (PBUIPosterHomeViewController *poster in P18HomePosters().allObjects) {
        UIView *view = poster.viewIfLoaded;
        if (view &&
            ([view isDescendantOfView:legacyView] || [legacyView isDescendantOfView:view])) {
            P18SetDimOpacity(legacyView, 0.0, NO);
            return;
        }
    }
    P18SetDimOpacity(legacyView, dimmed && controller.activeVariant == 1 ? 0.4 : 0.0, animated);
}

UIColor *P18SuggestedWallpaperTintColor(UIWindowScene *scene) {
    // Legacy poster metadata lacks the preferred/derived accent palette.
    // Preserve the native title-color fallback when that palette is unavailable.
    if (!scene) {
        return nil;
    }

    Class posterClass = NSClassFromString(@"PBUIPosterHomeViewController");
    if (!posterClass) {
        return nil;
    }

    for (PBUIPosterHomeViewController *poster in P18HomePosters().allObjects) {
        if (![poster isKindOfClass:posterClass]) {
            continue;
        }
        UIWindow *window = poster.viewIfLoaded.window;
        if (!window || window.windowScene != scene) {
            continue;
        }

        // The native picker uses the current poster scene, falling back to its
        // counterpart when that scene has not been attached yet.
        id applicableScene = P18PosterObjectForSelector(poster, @"scene");
        if (!applicableScene) {
            id counterpart = P18PosterObjectForSelector(poster, @"counterpart");
            applicableScene = P18PosterObjectForSelector(counterpart, @"scene");
        }

        id settings = P18PosterObjectForSelector(applicableScene, @"settings");
        id configuredProperties =
            P18PosterObjectForSelector(settings, @"pr_posterConfiguredProperties");
        id titleStyle =
            P18PosterObjectForSelector(configuredProperties, @"titleStyleConfiguration");
        id effectiveTitleColor = P18PosterObjectForSelector(titleStyle, @"effectiveTitleColor");
        id color = P18PosterObjectForSelector(effectiveTitleColor, @"color");
        if (![color isKindOfClass:UIColor.class]) {
            continue;
        }
        return [color colorWithAlphaComponent:1.0];
    }

    return nil;
}
