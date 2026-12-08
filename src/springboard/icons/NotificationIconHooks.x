#import "../../consumers/P18ConsumerIcons.h"
#import "../P18Hooks.h"

#import <objc/runtime.h>
#import <string.h>

@interface NCBadgedIconView : UIView
- (UIView *)iconView;
@end

@interface NCNotificationRequest : NSObject
@property (nonatomic, readonly) NSString *sectionIdentifier;
@property (nonatomic, readonly) NSString *contactIdentifier;
@end

@interface NCNotificationViewController : UIViewController
@property (nonatomic, readonly) NCNotificationRequest *notificationRequest;
@end

@interface P18NotificationArtwork : NSObject
@property (nonatomic, weak) UIImageView *imageView;
@property (nonatomic, strong) UIImage *original;
@property (nonatomic, strong) UIImage *displayed;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, strong) P18PublishedAppearance *appliedAppearance;
@property (nonatomic, strong) P18PublishedAppearance *requestedAppearance;
@property (nonatomic, copy) P18ConsumerIconReadyHandler iconReady;
@end

@implementation P18NotificationArtwork
@end

static Class P18NotificationControllerClass;
static Class P18NotificationRequestClass;
static char P18NotificationArtworkKey;
static NSHashTable<NCBadgedIconView *> *P18NotificationIcons;

static NSString *P18NotificationBundleIdentifier(NCBadgedIconView *view) {
    NCNotificationViewController *notification = nil;
    for (UIResponder *responder = view.nextResponder; responder;
         responder = responder.nextResponder) {
        if ([responder isKindOfClass:P18NotificationControllerClass]) {
            notification = (NCNotificationViewController *)responder;
            break;
        }
    }

    NCNotificationRequest *request = notification.notificationRequest;
    if (![request isKindOfClass:P18NotificationRequestClass])
        return nil;
    // Communication notifications may put a contact photo in the primary icon view.
    if ([request respondsToSelector:@selector(contactIdentifier)] && request.contactIdentifier)
        return nil;
    NSString *identifier = request.sectionIdentifier;
    return [identifier isKindOfClass:NSString.class] && identifier.length ? identifier : nil;
}

static void P18RestoreNotificationArtwork(P18NotificationArtwork *artwork) {
    UIImageView *imageView = artwork.imageView;
    UIImage *displayed = artwork.displayed;
    artwork.displayed = nil;
    artwork.appliedAppearance = nil;
    artwork.requestedAppearance = nil;
    artwork.iconReady = nil;
    if (displayed && imageView.image == displayed)
        imageView.image = artwork.original;
}

static void P18UpdateNotificationIcon(NCBadgedIconView *view, BOOL renderCompleted) {
    UIView *iconView = view.window ? view.iconView : nil;
    UIImageView *imageView =
        [iconView isKindOfClass:UIImageView.class] ? (UIImageView *)iconView : nil;
    NSString *identifier = imageView ? P18NotificationBundleIdentifier(view) : nil;
    P18NotificationArtwork *artwork = objc_getAssociatedObject(view, &P18NotificationArtworkKey);
    UIImage *currentImage = imageView.image;
    BOOL sameSource = artwork && artwork.imageView == imageView &&
        (currentImage == artwork.original || currentImage == artwork.displayed);
    BOOL sameIdentifier = [artwork.identifier isEqualToString:identifier];
    if (identifier && sameSource && !sameIdentifier) {
        // The reused card may receive its new request before its native icon.
        P18RestoreNotificationArtwork(artwork);
        return;
    }
    if (artwork && (!identifier || !sameSource)) {
        P18RestoreNotificationArtwork(artwork);
        objc_setAssociatedObject(view, &P18NotificationArtworkKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        artwork = nil;
        renderCompleted = NO;
    }

    P18PublishedAppearance *appearance = identifier ? P18ReadPublishedAppearance() : nil;
    if (!appearance || appearance.style == P18IconImageStyleLight) {
        P18RestoreNotificationArtwork(artwork);
        if (identifier)
            [P18NotificationIcons addObject:view];
        else
            [P18NotificationIcons removeObject:view];
        return;
    }
    UIImage *source = artwork.original ?: imageView.image;
    if (![source isKindOfClass:UIImage.class] || !source.CGImage || source.isSymbolImage ||
        source.renderingMode == UIImageRenderingModeAlwaysTemplate)
        return;

    if (!artwork) {
        artwork = [P18NotificationArtwork new];
        artwork.imageView = imageView;
        artwork.original = source;
        artwork.identifier = identifier;
        objc_setAssociatedObject(view, &P18NotificationArtworkKey, artwork,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [P18NotificationIcons addObject:view];
    if (artwork.appliedAppearance == appearance && imageView.image == artwork.displayed)
        return;

    BOOL reuseCompletedRender = renderCompleted && artwork.requestedAppearance == appearance;
    if (artwork.requestedAppearance != appearance) {
        artwork.requestedAppearance = appearance;
        __weak NCBadgedIconView *weakView = view;
        __weak P18NotificationArtwork *weakArtwork = artwork;
        artwork.iconReady = ^{
            NCBadgedIconView *current = weakView;
            P18NotificationArtwork *expected = weakArtwork;
            if (current && expected &&
                objc_getAssociatedObject(current, &P18NotificationArtworkKey) == expected &&
                expected.requestedAppearance == appearance) {
                P18UpdateNotificationIcon(current, YES);
            }
        };
    }

    // Reuse the same callback across layouts so failed or evicted renders
    // can be retried without registering duplicate callbacks.
    BOOL ready = NO;
    UIImage *image =
        P18ConsumerIcon(source, identifier, reuseCompletedRender ? nil : artwork.iconReady, &ready);
    if (ready && image) {
        artwork.appliedAppearance = appearance;
        artwork.displayed = image;
        if (imageView.image != image)
            imageView.image = image;
    }
}

%group NotificationIconAppearance
%hook NCBadgedIconView

- (void)layoutSubviews {
    %orig;
    P18UpdateNotificationIcon(self, NO);
}

- (void)didMoveToWindow {
    %orig;
    P18UpdateNotificationIcon(self, NO);
}

%end
%end

static BOOL P18NotificationMethodMatches(Class cls, SEL selector, const char *encoding) {
    Method method = class_getInstanceMethod(cls, selector);
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

void P18InstallNotificationIconHooks(void) {
    Class badgedIcon = NSClassFromString(@"NCBadgedIconView");
    Class controller = NSClassFromString(@"NCNotificationViewController");
    Class request = NSClassFromString(@"NCNotificationRequest");
    if (!P18NotificationMethodMatches(badgedIcon, @selector(iconView), "@16@0:8") ||
        !P18NotificationMethodMatches(badgedIcon, @selector(layoutSubviews), "v16@0:8") ||
        !P18NotificationMethodMatches(badgedIcon, @selector(didMoveToWindow), "v16@0:8") ||
        !P18NotificationMethodMatches(controller, @selector(notificationRequest), "@16@0:8") ||
        !P18NotificationMethodMatches(request, @selector(sectionIdentifier), "@16@0:8")) {
        NSLog(@"Palette18: notification icon hooks unavailable");
        return;
    }

    P18NotificationControllerClass = controller;
    P18NotificationRequestClass = request;
    P18NotificationIcons = [NSHashTable weakObjectsHashTable];
    %init(NotificationIconAppearance, NCBadgedIconView = badgedIcon);
    P18ObservePublishedAppearance(^{
        for (NCBadgedIconView *view in P18NotificationIcons.allObjects)
            P18UpdateNotificationIcon(view, NO);
    });
}
