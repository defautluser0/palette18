#import "P18IconAccessoryUpdate.h"
#import "../icons/P18IconImageSizeTransition.h"

#import "../../private/SBIconAccessory.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <string.h>

static UIView *P18CurrentAccessoryView(SBIconView *iconView) {
    Ivar ivar = class_getInstanceVariable([iconView class], "_accessoryView");
    const char *type = ivar ? ivar_getTypeEncoding(ivar) : NULL;
    if (!ivar || !type || strcmp(type, "@\"UIView<SBIconAccessoryView>\"") != 0) {
        return nil;
    }

    id accessoryView = object_getIvar(iconView, ivar);
    return [accessoryView isKindOfClass:UIView.class] ? accessoryView : nil;
}

void P18UpdateIconAccessoryAfterImageInfoChange(SBIconView *iconView, BOOL animated) {
    if (!NSThread.isMainThread || !iconView ||
        ![iconView respondsToSelector:@selector(_updateAccessoryViewAnimated:)] ||
        ![iconView respondsToSelector:@selector(shouldShowAccessoryView)] ||
        !iconView.shouldShowAccessoryView) {
        return;
    }
    if ([iconView respondsToSelector:@selector(customIconImageViewController)] &&
        iconView.customIconImageViewController) {
        return;
    }

    UIView *accessoryView = P18CurrentAccessoryView(iconView);
    UIView *iconImageView = [iconView _iconImageView];
    BOOL accessorySharesIconImageParent =
        accessoryView && iconImageView && accessoryView.superview == iconImageView;
    CGPoint startPosition = accessoryView.layer.position;

    // SpringBoard refreshes accessory content without an animator. Keep text
    // measurement out of the outer size transaction so reversing the size
    // change doesn't squeeze the badge text between intermediate widths.
    [UIView performWithoutAnimation:^{
        [iconView _updateAccessoryViewAnimated:NO];
    }];
    void (^layoutAccessory)(void) = ^{
        [iconView setNeedsLayout];
        [iconView layoutIfNeeded];

        if (animated && accessorySharesIconImageParent &&
            ![iconImageView isKindOfClass:NSClassFromString(@"SBFolderIconImageView")] &&
            P18CurrentAccessoryView(iconView) == accessoryView &&
            accessoryView.superview == iconImageView) {
            P18AnimateIconAccessoryPosition(accessoryView, startPosition);
        }
    };

    if (animated) {
        layoutAccessory();
    } else {
        [UIView performWithoutAnimation:layoutAccessory];
    }
}

void P18FinishIconAccessorySizeLayout(SBIconView *iconView) {
    UIView *accessory = P18CurrentAccessoryView(iconView);
    if (![accessory isKindOfClass:NSClassFromString(@"SBIconBadgeView")])
        return;
    CALayer *layer = accessory.layer;
    for (NSString *key in layer.animationKeys) {
        CAAnimation *animation = [layer animationForKey:key];
        if (![animation isKindOfClass:CAPropertyAnimation.class])
            continue;
        NSString *keyPath = [(CAPropertyAnimation *)animation keyPath];
        // The native size transition moves the badge as a whole. iOS 16 also
        // animates intermediate text bounds when updating the label allowance.
        if ([keyPath isEqualToString:@"bounds"] || [keyPath hasPrefix:@"bounds."])
            [layer removeAnimationForKey:key];
    }
}
