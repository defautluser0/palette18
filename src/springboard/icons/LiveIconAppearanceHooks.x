#import "P18LiveIconAppearance.h"
#import "P18CalendarIconAppearance.h"
#import <dlfcn.h>

#import "P18IconAppearance.h"
#import "P18IconAppearanceInternal.h"
#import "../../private/LiveIcons.h"

%group P18LegacyClockAppearance

%hook SBHClockApplicationIconImageView

- (UIImage *)contentsImage {
    UIImage *matchingImage = nil;
    if (P18MatchingIconAppearanceForImageView(self, NULL, &matchingImage) &&
        matchingImage.CGImage) {
        // The matching launch view is seeded with the already displayed dial.
        // Clock hands remain live CALayers and continue ticking independently.
        return matchingImage;
    }
    P18ClockAppearanceContext previous = P18PushClockAppearanceContext(self);
    UIImage *image = %orig;
    P18PopClockAppearanceContext(previous);
    return P18RenderClockContentsImage(self, image);
}

- (UIImage *)squareContentsImage {
    P18ClockAppearanceContext previous = P18PushClockAppearanceContext(self);
    UIImage *image = %orig;
    P18PopClockAppearanceContext(previous);
    return P18RenderClockContentsImage(self, image);
}

- (void)applyMetrics:(const void *)metrics {
    P18ClockAppearanceContext previous = P18PushClockAppearanceContext(self);
    %orig(metrics);
    P18PopClockAppearanceContext(previous);
}

- (void)updateImageAnimated:(BOOL)animated {
    P18ClockAppearanceContext previous = P18PushClockAppearanceContext(self);
    %orig(animated);
    P18PopClockAppearanceContext(previous);
}

- (void)updateUnanimated {
    P18ClockAppearanceContext previous = P18PushClockAppearanceContext(self);
    %orig;
    P18PopClockAppearanceContext(previous);
}

- (void)prepareForReuse {
    P18InvalidateClockArtwork(self);
    P18InvalidateClockRefreshToken(self);
    %orig;
}

- (void)setCurrentNumberingSystem:(NSString *)numberingSystem {
    P18InvalidateClockArtwork(self);
    %orig(numberingSystem);
}

- (void)setIcon:(id)icon location:(NSString *)location animated:(BOOL)animated {
    if (self.icon != icon) {
        P18InvalidateClockArtwork(self);
        P18InvalidateClockRefreshToken(self);
    }
    %orig(icon, location, animated);
}

+ (id)imageSetForMetrics:(const void *)metrics {
    if (P18ClockAppearanceContextIsActive() &&
        P18CurrentClockAppearanceStyle() != P18IconImageStyleLight) {
        return [self makeImageSetForMetrics:metrics];
    }
    return %orig(metrics);
}

+ (UIColor *)hoursMinutesHandColor {
    if (!P18ClockAppearanceContextIsActive()) {
        return %orig;
    }
    if (P18CurrentClockAppearanceStyle() == P18IconImageStyleDark) {
        return UIColor.whiteColor;
    }
    if (P18CurrentClockAppearanceStyle() == P18IconImageStyleTinted &&
        P18CurrentClockTintColor()) {
        return P18CurrentClockTintColor();
    }
    return %orig;
}

+ (UIColor *)secondsHandColor {
    if (P18ClockAppearanceContextIsActive() &&
        P18CurrentClockAppearanceStyle() == P18IconImageStyleTinted &&
        P18CurrentClockTintColor()) {
        return P18CurrentClockTintColor();
    }
    // iOS 18 keeps the native orange seconds hand in both Light and Dark.
    return %orig;
}

%end

%end

%group P18CalendarAppearance

%hook CUIKIcon
- (ISImage *)imageForImageDescriptor:(ISImageDescriptor *)descriptor {
    ISImage *image = %orig;
    if (image.CGImage && P18CalendarCurrentCapturePass() == P18CalendarCapturePassNone) {
        P18RememberCalendarRecipe(image.CGImage, self.dateComponents, self.calendar,
            self.format, descriptor.size, descriptor.scale, [self.iconGenerator class]);
    }
    return image;
}
%end

%hook CUIKDefaultIconGenerator
- (UIColor *)_iconBlackColor {
    return P18CalendarCurrentCapturePass() == P18CalendarCapturePassNone ? %orig : UIColor.whiteColor;
}
- (UIColor *)_iconRedColor {
    return P18CalendarCurrentCapturePass() == P18CalendarCapturePassDark ? UIColor.systemRedColor : %orig;
}
- (UIColor *)_colorForDayOfWeek {
    if (P18CalendarCurrentCapturePass() == P18CalendarCapturePassTintable)
        return [UIColor colorWithWhite:209.0 / 255.0 alpha:1.0];
    return %orig;
}
- (void)_drawIconInContext:(CGContextRef)context iconBase:(UIImage *)base {
    P18CalendarCapturePass pass = P18CalendarCurrentCapturePass();
    if (pass == P18CalendarCapturePassNone) { %orig(context, base); return; }
    CGContextSaveGState(context);
    if (P18CalendarDrawBackground(context, self.canvasSize, pass)) {
        CGContextSetBlendMode(context, kCGBlendModeNormal);
        [self _drawDayNumber];
        [self _drawDateName];
    }
    CGContextRestoreGState(context);
}
%end
%end

void P18InstallLiveIconAppearanceHooks(void) {
    if (P18SupportsLegacyClockImageAppearanceHooks()) {
        %init(P18LegacyClockAppearance);
    }
    dlopen("/System/Library/PrivateFrameworks/CalendarUIKit.framework/CalendarUIKit", RTLD_LAZY | RTLD_LOCAL);
    Class icon = NSClassFromString(@"CUIKIcon");
    Class generator = NSClassFromString(@"CUIKDefaultIconGenerator");
    if (!class_getInstanceMethod(icon, @selector(imageForImageDescriptor:)) ||
        !class_getInstanceMethod(generator, @selector(_drawIconInContext:iconBase:)) ||
        !class_getInstanceMethod(generator, @selector(_iconBlackColor)) ||
        !class_getInstanceMethod(generator, @selector(_iconRedColor)) ||
        !class_getInstanceMethod(generator, @selector(_colorForDayOfWeek))) return;
    %init(P18CalendarAppearance);
}
