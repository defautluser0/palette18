#import "P18WidgetSize.h"

#import "../../customization/P18CustomizationController.h"
#import "../../private/ChronoUIServices.h"
#import "../../private/SpringBoardHome.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#import <string.h>

@interface P18WidgetResizeRequest : NSObject
@property (nonatomic, weak) SBHWidgetStackViewController *stack;
@property (nonatomic, weak) SBHWidgetContainerViewController *oldContainer;
@property (nonatomic, weak) SBHMultiplexingManager *oldMultiplexingManager;
@property (nonatomic, strong) id oldMultiplexingIdentifier;
@property (nonatomic) CGSize targetSize;
@property (nonatomic) BOOL oldHostWasRemoved;
@property (nonatomic, weak) SBHWidgetContainerView *layoutView;
@end

@implementation P18WidgetResizeRequest
@end

@interface P18WidgetRemovalToken : NSObject
@property (nonatomic, weak) SBHWidgetStackViewController *stack;
@property (nonatomic, strong) id identifier;
@property (nonatomic, strong) SBHWidgetContainerViewController *container;
@property (nonatomic, weak) SBHMultiplexingManager *manager;
@property (nonatomic, strong) id multiplexingIdentifier;
@property (nonatomic, weak) P18WidgetResizeRequest *request;
@end

@implementation P18WidgetRemovalToken
@end

static NSMapTable<SBHWidgetStackViewController *,
                  NSMutableDictionary<id<NSCopying>, P18WidgetResizeRequest *> *>
    *P18WidgetResizeRequestsByStack;
static P18WidgetResizeRequest *P18MetricsRequestInProgress;
static BOOL P18WidgetHostHandoffHooksInstalled;
// 20H392 viewWillLayoutSubviews passes mode 4 when its widget scroll view is idle.
static const NSUInteger P18IdleWidgetStackLayoutMode = 4;

static BOOL P18HasFiniteSize(CGSize size) {
    return isfinite(size.width) && isfinite(size.height) && size.width > 0.0 && size.height > 0.0;
}

static BOOL P18SizesEqual(CGSize lhs, CGSize rhs) {
    static const CGFloat tolerance = 1.0 / 64.0;
    return fabs(lhs.width - rhs.width) <= tolerance && fabs(lhs.height - rhs.height) <= tolerance;
}

static NSMutableDictionary<id<NSCopying>, P18WidgetResizeRequest *> *
P18RequestsForStack(SBHWidgetStackViewController *stack, BOOL create) {
    if (!stack || !P18WidgetResizeRequestsByStack) {
        return nil;
    }
    NSMutableDictionary *requests = [P18WidgetResizeRequestsByStack objectForKey:stack];
    if (!requests && create) {
        requests = [NSMutableDictionary dictionary];
        [P18WidgetResizeRequestsByStack setObject:requests forKey:stack];
    }
    return requests;
}

static P18WidgetResizeRequest *P18RequestForStack(SBHWidgetStackViewController *stack,
                                                  id identifier) {
    if (!identifier) {
        return nil;
    }
    return P18RequestsForStack(stack, NO)[identifier];
}

static BOOL P18HasABI(Class owner, SEL selector, const char *encoding) {
    Method method = owner ? class_getInstanceMethod(owner, selector) : NULL;
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

static NSDictionary *P18ContainerMapForStack(SBHWidgetStackViewController *stack) {
    SEL selector = @selector(widgetContainerViewControllers);
    if (!P18HasABI(object_getClass(stack), selector, "@16@0:8")) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(stack, selector);
}

static id P18WidgetIdentifier(id dataSource) {
    SEL selector = NSSelectorFromString(@"uniqueIdentifier");
    if (!P18HasABI(object_getClass(dataSource), selector, "@16@0:8")) {
        return nil;
    }
    id identifier = ((id (*)(id, SEL))objc_msgSend)(dataSource, selector);
    return ([identifier isKindOfClass:NSString.class] || [identifier isKindOfClass:NSUUID.class])
               ? identifier
               : nil;
}

static SBHMultiplexingViewController *P18MultiplexingController(UIViewController *controller) {
    if ([controller isKindOfClass:NSClassFromString(@"SBHMultiplexingViewController")]) {
        return (SBHMultiplexingViewController *)controller;
    }
    SEL selector = NSSelectorFromString(@"multiplexingViewController");
    if (P18HasABI(object_getClass(controller), selector, "@16@0:8")) {
        return ((id (*)(id, SEL))objc_msgSend)(controller, selector);
    }
    return nil;
}

static UIViewController *P18MultiplexedController(SBHMultiplexingViewController *controller) {
    SEL selector = @selector(multiplexedViewController);
    return P18HasABI(object_getClass(controller), selector, "@16@0:8")
               ? ((id (*)(id, SEL))objc_msgSend)(controller, selector)
               : nil;
}

static UIViewController *
P18WidgetControllerForContainer(SBHWidgetContainerViewController *container) {
    SEL selector = @selector(widgetViewController);
    if (!P18HasABI(object_getClass(container), selector, "@16@0:8")) {
        return nil;
    }
    UIViewController *controller = ((id (*)(id, SEL))objc_msgSend)(container, selector);
    SBHMultiplexingViewController *multiplexing = P18MultiplexingController(controller);
    return P18MultiplexedController(multiplexing) ?: controller;
}

static SBHMultiplexingViewController *
P18MultiplexingForContainer(SBHWidgetContainerViewController *container) {
    SEL selector = @selector(widgetViewController);
    if (!P18HasABI(object_getClass(container), selector, "@16@0:8")) {
        return nil;
    }
    UIViewController *controller = ((id (*)(id, SEL))objc_msgSend)(container, selector);
    return P18MultiplexingController(controller);
}

static CHUISWidgetHostViewController *
P18HostForContainer(SBHWidgetContainerViewController *container) {
    UIViewController *controller = P18WidgetControllerForContainer(container);
    return [controller isKindOfClass:NSClassFromString(@"CHUISWidgetHostViewController")] &&
                   P18HasABI(object_getClass(controller), @selector(metrics), "@16@0:8") &&
                   P18HasABI(object_getClass(((CHUISWidgetHostViewController *)controller).metrics),
                             @selector(size), "{CGSize=dd}16@0:8")
               ? (CHUISWidgetHostViewController *)controller
               : nil;
}

void P18RefreshStagedWidgetHost(SBIconView *iconView) {
    if (!P18WidgetHostHandoffHooksInstalled || !NSThread.isMainThread || !iconView.window) {
        return;
    }
    SBHWidgetStackViewController *stack = (id)iconView.customIconImageViewController;
    SEL sourceSelector = @selector(visiblyActiveDataSource);
    SEL scrollViewSelector = @selector(scrollView);
    if (!P18HasABI(object_getClass(stack), sourceSelector, "@16@0:8") ||
        !P18HasABI(object_getClass(stack), scrollViewSelector, "@16@0:8")) {
        return;
    }
    id stackScrollView = ((id (*)(id, SEL))objc_msgSend)(stack, scrollViewSelector);
    SEL isScrollingSelector = NSSelectorFromString(@"isScrolling");
    if (!P18HasABI(object_getClass(stackScrollView), isScrollingSelector, "B16@0:8") ||
        ((BOOL (*)(id, SEL))objc_msgSend)(stackScrollView, isScrollingSelector)) {
        return;
    }
    id dataSource = ((id (*)(id, SEL))objc_msgSend)(stack, sourceSelector);
    id identifier = P18WidgetIdentifier(dataSource);
    P18WidgetResizeRequest *request = P18RequestForStack(stack, identifier);
    if (!request || request.stack != stack || request.oldHostWasRemoved) {
        return;
    }
    SBHWidgetContainerViewController *oldContainer = request.oldContainer;
    UIView *layoutView = request.layoutView;
    UIView *stackView = stack.viewIfLoaded;
    CHUISWidgetHostViewController *oldHost = P18HostForContainer(oldContainer);
    if (!oldHost || P18ContainerMapForStack(stack)[identifier] != oldContainer ||
        stackView.window != iconView.window || layoutView.window != iconView.window ||
        ![layoutView isDescendantOfView:iconView] ||
        !P18SizesEqual(request.targetSize, layoutView.bounds.size) ||
        P18SizesEqual(oldHost.metrics.size, request.targetSize)) {
        return;
    }

    SBHMultiplexingManager *manager = request.oldMultiplexingManager;
    SBHMultiplexingViewController *multiplexing = P18MultiplexingForContainer(oldContainer);
    id multiplexingIdentifier = request.oldMultiplexingIdentifier;
    SEL activeSelector = @selector(activeMultiplexingViewControllerForIdentifier:);
    SEL removeSelector = NSSelectorFromString(@"_removeWidget:animated:");
    SEL layoutSelector = NSSelectorFromString(@"_layoutWithAnimationUpdateMode:");
    if (!multiplexing || !multiplexingIdentifier ||
        !P18HasABI(object_getClass(manager), activeSelector, "@24@0:8@16") ||
        !P18HasABI(object_getClass(stack), removeSelector, "v28@0:8@16B24") ||
        !(P18HasABI(object_getClass(stack), layoutSelector, "v24@0:8Q16") ||
          P18HasABI(object_getClass(stack), layoutSelector, "v24@0:8q16")) ||
        [manager activeMultiplexingViewControllerForIdentifier:multiplexingIdentifier] !=
            multiplexing) {
        return;
    }

    [UIView performWithoutAnimation:^{
        ((void (*)(id, SEL, id, BOOL))objc_msgSend)(stack, removeSelector, dataSource, NO);
        // The stack's layout recreates a missing container, then positions it in
        // the scroll view and updates clipping, hit testing and the background.
        [stackView setNeedsLayout];
        [stackView layoutIfNeeded];
        if (!P18ContainerMapForStack(stack)[identifier]) {
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(stack, layoutSelector,
                                                          P18IdleWidgetStackLayoutMode);
        }
    }];
}

static void P18StageWidgetResize(SBHWidgetContainerView *container) {
    if (!NSThread.isMainThread || !P18WidgetResizeRequestsByStack) {
        return;
    }
    SBIconView *iconView = nil;
    for (UIView *view = container; view; view = view.superview) {
        if ([view isKindOfClass:NSClassFromString(@"SBIconView")]) {
            iconView = (SBIconView *)view;
            break;
        }
    }
    UIWindowScene *scene = container.window.windowScene;
    if (!iconView || ![iconView.location isEqualToString:@"SBIconLocationRoot"] || !scene ||
        ![P18CustomizationController controllerForWindowScene:scene]) {
        return;
    }
    SBHWidgetStackViewController *stack =
        [iconView.customIconImageViewController
            isKindOfClass:NSClassFromString(@"SBHWidgetStackViewController")]
            ? (SBHWidgetStackViewController *)iconView.customIconImageViewController
            : nil;
    SEL activeDataSourceSelector = @selector(visiblyActiveDataSource);
    if (!P18HasABI(object_getClass(stack), activeDataSourceSelector, "@16@0:8") ||
        !P18HasABI(object_getClass(stack), @selector(widgetContainerViewControllers), "@16@0:8")) {
        return;
    }
    id dataSource = ((id (*)(id, SEL))objc_msgSend)(stack, activeDataSourceSelector);
    id identifier = P18WidgetIdentifier(dataSource);
    if (!stack || !identifier) {
        return;
    }
    NSDictionary *containerMap = P18ContainerMapForStack(stack);
    SBHWidgetContainerViewController *containerController =
        [containerMap[identifier]
            isKindOfClass:NSClassFromString(@"SBHWidgetContainerViewController")]
            ? containerMap[identifier]
            : nil;
    CHUISWidgetHostViewController *host = P18HostForContainer(containerController);
    SBHMultiplexingViewController *multiplexing = P18MultiplexingForContainer(containerController);
    SEL managerSelector = @selector(multiplexingManager);
    SEL identifierSelector = @selector(identifier);
    if (!P18HasABI(object_getClass(multiplexing), managerSelector, "@16@0:8") ||
        !P18HasABI(object_getClass(multiplexing), identifierSelector, "@16@0:8")) {
        return;
    }
    SBHMultiplexingManager *manager =
        ((id (*)(id, SEL))objc_msgSend)(multiplexing, managerSelector);
    id multiplexingIdentifier = ((id (*)(id, SEL))objc_msgSend)(multiplexing, identifierSelector);
    CGSize targetSize = container.bounds.size;
    if (!host || !P18HasFiniteSize(targetSize)) {
        return;
    }
    NSMutableDictionary *requests = P18RequestsForStack(stack, YES);
    P18WidgetResizeRequest *existing = requests[identifier];
    if (P18SizesEqual(host.metrics.size, targetSize)) {
        [requests removeObjectForKey:identifier];
        if (!requests.count) {
            [P18WidgetResizeRequestsByStack removeObjectForKey:stack];
        }
        return;
    }
    if (!manager || !multiplexingIdentifier ||
        ![manager respondsToSelector:@selector(activeMultiplexingViewControllerForIdentifier:)] ||
        ![manager respondsToSelector:@selector(discardCachedRecentViewControllersForIdentifier:)]) {
        return;
    }
    P18WidgetResizeRequest *request = existing;
    BOOL matchesExisting =
        existing && existing.stack == stack && P18SizesEqual(existing.targetSize, targetSize) &&
        existing.oldContainer == containerController && !existing.oldHostWasRemoved;
    if (!matchesExisting) {
        request = [P18WidgetResizeRequest new];
        request.stack = stack;
        request.oldContainer = containerController;
        request.oldMultiplexingManager = manager;
        request.oldMultiplexingIdentifier = multiplexingIdentifier;
        request.targetSize = targetSize;
        requests[identifier] = request;
    }
    request.layoutView = container;
}

void P18UpdateWidgetHostSize(SBHWidgetContainerView *container) {
    // iOS 16 caches the container and CHUIS host by configuration ID. Keep the
    // request until native removal makes both cached entries safe to replace.
    P18StageWidgetResize(container);
}

id P18WidgetHostWillRemove(SBHWidgetStackViewController *stack, id dataSource) {
    if (!NSThread.isMainThread || !P18WidgetResizeRequestsByStack) {
        return nil;
    }
    id identifier = P18WidgetIdentifier(dataSource);
    P18WidgetResizeRequest *request = P18RequestForStack(stack, identifier);
    if (!request || request.stack != stack || !request.oldContainer || request.oldHostWasRemoved) {
        return nil;
    }
    NSDictionary *containerMap = P18ContainerMapForStack(stack);
    if (!containerMap) {
        return nil;
    }
    if (containerMap[identifier] != request.oldContainer) {
        return nil;
    }
    SBHMultiplexingManager *manager = request.oldMultiplexingManager;
    id multiplexingIdentifier = request.oldMultiplexingIdentifier;
    if (!manager || !multiplexingIdentifier ||
        ![manager respondsToSelector:@selector(activeMultiplexingViewControllerForIdentifier:)] ||
        ![manager respondsToSelector:@selector(discardCachedRecentViewControllersForIdentifier:)]) {
        return nil;
    }
    P18WidgetRemovalToken *token = [P18WidgetRemovalToken new];
    token.stack = stack;
    token.identifier = identifier;
    token.container = request.oldContainer;
    token.manager = manager;
    token.multiplexingIdentifier = multiplexingIdentifier;
    token.request = request;
    return token;
}

void P18WidgetHostDidRemove(SBHWidgetStackViewController *stack, id dataSource, id rawToken) {
    if (!NSThread.isMainThread || ![rawToken isKindOfClass:P18WidgetRemovalToken.class]) {
        return;
    }
    P18WidgetRemovalToken *token = rawToken;
    id identifier = P18WidgetIdentifier(dataSource);
    P18WidgetResizeRequest *request = token.request;
    SBHMultiplexingManager *manager = token.manager;
    id multiplexingIdentifier = token.multiplexingIdentifier;
    if (token.stack != stack || !request || request.stack != stack ||
        ![token.identifier isEqual:identifier] || !manager || !multiplexingIdentifier) {
        return;
    }
    if ([manager activeMultiplexingViewControllerForIdentifier:multiplexingIdentifier]) {
        return;
    }
    NSDictionary *containerMap = P18ContainerMapForStack(stack);
    if (!containerMap || containerMap[identifier] == token.container) {
        return;
    }
    [manager discardCachedRecentViewControllersForIdentifier:multiplexingIdentifier];
    request.oldHostWasRemoved = YES;
}

static CHSWidgetMetrics *P18MetricsWithSize(CHSWidgetMetrics *metrics, CGSize size) {
    Class cls = object_getClass(metrics);
    SEL initializer = @selector(initWithSize:cornerRadius:scaleFactor:fontStyle:safeAreaInsets:);
    if (!metrics ||
        !P18HasABI(cls, initializer, "@88@0:8{CGSize=dd}16d32d40q48{CHSEdgeInsets=dddd}56")) {
        return nil;
    }
    if (!P18HasABI(cls, @selector(cornerRadius), "d16@0:8") ||
        !P18HasABI(cls, @selector(scaleFactor), "d16@0:8") ||
        !P18HasABI(cls, @selector(fontStyle), "q16@0:8") ||
        !P18HasABI(cls, @selector(safeAreaInsets), "{CHSEdgeInsets=dddd}16@0:8")) {
        return nil;
    }
    return ((id (*)(id, SEL, CGSize, double, double, long long, CHSEdgeInsets))objc_msgSend)(
        [cls alloc], initializer, size, metrics.cornerRadius, metrics.scaleFactor,
        metrics.fontStyle, metrics.safeAreaInsets);
}

CHSWidgetMetrics *P18MetricsForPendingWidgetResize(CHSWidgetMetrics *metrics) {
    P18WidgetResizeRequest *request = P18MetricsRequestInProgress;
    if (!request || !request.oldHostWasRemoved || !P18HasFiniteSize(request.targetSize) ||
        !metrics || !P18HasABI(object_getClass(metrics), @selector(size), "{CGSize=dd}16@0:8") ||
        P18SizesEqual(metrics.size, request.targetSize)) {
        return metrics;
    }
    return P18MetricsWithSize(metrics, request.targetSize) ?: metrics;
}

id P18BeginWidgetMetricsRequest(SBHWidgetStackViewController *stack, id dataSource,
                                CGSize requestedSize) {
    P18WidgetResizeRequest *previous = P18MetricsRequestInProgress;
    id identifier = P18WidgetIdentifier(dataSource);
    P18WidgetResizeRequest *request = P18RequestForStack(stack, identifier);
    P18MetricsRequestInProgress = request && request.stack == stack && request.oldHostWasRemoved &&
                                          P18SizesEqual(request.targetSize, requestedSize)
                                      ? request
                                      : nil;
    return previous;
}

void P18EndWidgetMetricsRequest(id previous) {
    P18MetricsRequestInProgress = previous;
}

void P18CompleteWidgetMetricsRequest(SBHWidgetStackViewController *stack, id dataSource) {
    id identifier = P18WidgetIdentifier(dataSource);
    P18WidgetResizeRequest *request = P18RequestForStack(stack, identifier);
    if (!request || request.stack != stack || !request.oldHostWasRemoved) {
        return;
    }
    NSDictionary *containerMap = P18ContainerMapForStack(stack);
    if (!containerMap) {
        return;
    }
    SBHWidgetContainerViewController *container = containerMap[identifier];
    CHUISWidgetHostViewController *host = P18HostForContainer(container);
    if (host && P18SizesEqual(host.metrics.size, request.targetSize) &&
        container != request.oldContainer) {
        NSMutableDictionary *requests = P18RequestsForStack(stack, NO);
        [requests removeObjectForKey:identifier];
        if (!requests.count) {
            [P18WidgetResizeRequestsByStack removeObjectForKey:stack];
        }
    }
}

void P18InitializeWidgetResizeRequests(void) {
    if (!P18WidgetResizeRequestsByStack) {
        P18WidgetResizeRequestsByStack = [NSMapTable weakToStrongObjectsMapTable];
    }
}

void P18EnableWidgetHostHandoff(void) {
    P18WidgetHostHandoffHooksInstalled = YES;
}
