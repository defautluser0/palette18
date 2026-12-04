#import "../../private/SBIconListLayoutMetrics.h"
#import "../P18Hooks.h"

#import <math.h>
#import <stddef.h>
#import <objc/runtime.h>
#import <string.h>

static const unsigned long long P18LargeIconOptions = 0x18;
static __unsafe_unretained SBIconListView *P18LayoutMetricsListScope;

_Static_assert(sizeof(SBHIconGridSize) == 4, "Unexpected SBHIconGridSize ABI");
_Static_assert(sizeof(SBHIconGridSizeClassSizes) == 20,
               "Unexpected SBHIconGridSizeClassSizes ABI");
_Static_assert(sizeof(SBIconListLayoutMetricsParameters) == 0xe0,
               "Unexpected SBIconListLayoutMetricsParameters ABI");
_Static_assert(offsetof(SBIconListLayoutMetricsParameters, x15) == 0xc8,
               "Unexpected iconSpacing offset");
_Static_assert(offsetof(SBIconListLayoutMetricsParameters, x16) == 0xd8,
               "Unexpected layout metrics flags offset");

static const char *P18SkipTypeQualifiers(const char *type) {
    while (type && type[0] && strchr("rnNoORV", type[0])) {
        type++;
    }
    return type;
}

static BOOL P18HasExpectedMetricsFactoryABI(Class listClass) {
    Method method = class_getClassMethod(
        listClass, @selector(layoutMetricsForParameters:listModel:));
    if (!method) {
        return NO;
    }

    NSMethodSignature *signature =
        [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (!signature || signature.numberOfArguments != 4 ||
        P18SkipTypeQualifiers(signature.methodReturnType)[0] != '@' ||
        P18SkipTypeQualifiers([signature getArgumentTypeAtIndex:3])[0] != '@') {
        return NO;
    }

    const char *parameterType =
        P18SkipTypeQualifiers([signature getArgumentTypeAtIndex:2]);
    if (!parameterType || parameterType[0] != '^' || parameterType[1] != '{') {
        return NO;
    }

    NSUInteger encodedSize = 0;
    NSUInteger encodedAlignment = 0;
    @try {
        NSGetSizeAndAlignment(parameterType + 1, &encodedSize, &encodedAlignment);
    } @catch (__unused NSException *exception) {
        return NO;
    }
    return encodedSize == sizeof(SBIconListLayoutMetricsParameters) &&
           encodedAlignment == __alignof__(SBIconListLayoutMetricsParameters);
}

static BOOL P18HasExpectedInstanceMethod(Class cls, SEL selector, NSUInteger argumentCount) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method) {
        return NO;
    }
    NSMethodSignature *signature =
        [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    return signature && signature.numberOfArguments == argumentCount;
}

static BOOL P18UsesRootLargeSpacingBehavior(SBIconListView *list) {
    if (!list || ![list.iconLocation isEqualToString:@"SBIconLocationRoot"]) {
        return NO;
    }

    SBHDefaultIconListLayoutProvider *provider = list.layoutProvider;
    if (!provider || provider.screenType > 24 ||
        ![provider respondsToSelector:@selector(layoutOptionsForIconLocation:)]) {
        return NO;
    }

    unsigned long long options =
        [provider layoutOptionsForIconLocation:list.iconLocation];
    return (options & P18LargeIconOptions) == P18LargeIconOptions;
}

%group IconSpacing

%hook SBIconListView

- (SBIconListViewLayoutMetrics *)layoutMetrics {
    if (!NSThread.isMainThread) {
        return %orig;
    }

    SBIconListView *previousList = P18LayoutMetricsListScope;
    P18LayoutMetricsListScope = self;
    @try {
        return %orig;
    } @finally {
        P18LayoutMetricsListScope = previousList;
    }
}

+ (SBIconListViewLayoutMetrics *)
    layoutMetricsForParameters:(SBIconListLayoutMetricsParameters *)parameters
                     listModel:(id)model {
    if (!NSThread.isMainThread || !parameters) {
        return %orig;
    }
    SBIconListView *list = P18LayoutMetricsListScope;
    if (!P18UsesRootLargeSpacingBehavior(list)) {
        return %orig;
    }

    SBIconListLayoutMetricsParameters adjustedParameters = *parameters;
    SBIconListViewLayoutMetrics *firstMetrics = %orig(parameters, model);
    if (!firstMetrics || !isfinite(firstMetrics.iconSpacing.width) ||
        adjustedParameters.x15.height == firstMetrics.iconSpacing.width) {
        return firstMetrics;
    }

    // iOS 16 treats -123 spacing components as automatic. Make Y explicit to
    // reproduce iOS 18's horizontal-axis matching, rebuilding gridCellInfo too.
    adjustedParameters.x15.height = firstMetrics.iconSpacing.width;
    return %orig(&adjustedParameters, model);
}

%end

%end

void P18InstallIconSpacingHooks(void) {
    if (@available(iOS 16.0, *)) {
        Class listClass = NSClassFromString(@"SBIconListView");
        Class providerClass = NSClassFromString(@"SBHDefaultIconListLayoutProvider");
        Class metricsClass = NSClassFromString(@"SBIconListViewLayoutMetrics");
        if (!listClass || !providerClass || !metricsClass ||
            !P18HasExpectedMetricsFactoryABI(listClass) ||
            !P18HasExpectedInstanceMethod(listClass, @selector(layoutMetrics), 2) ||
            !P18HasExpectedInstanceMethod(listClass, @selector(iconLocation), 2) ||
            !P18HasExpectedInstanceMethod(listClass, @selector(layoutProvider), 2) ||
            !P18HasExpectedInstanceMethod(providerClass, @selector(screenType), 2) ||
            !P18HasExpectedInstanceMethod(providerClass,
                                          @selector(layoutOptionsForIconLocation:), 3) ||
            !P18HasExpectedInstanceMethod(metricsClass, @selector(iconSpacing), 2)) {
            NSLog(@"Palette18: icon spacing hooks unavailable");
            return;
        }

        %init(IconSpacing, SBIconListView = listClass);
    }
}
