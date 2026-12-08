#import "P18AppearanceNotification.h"

#import <math.h>
#import <notify.h>
#import <stdint.h>

const char P18AppearanceNotificationName[] = "moe.sayaome.palette18.appearance-state";
static const uint64_t P18AppearanceStateMagic = UINT64_C(0xA5) << 56;
static const uint64_t P18AppearanceStateMagicMask = UINT64_C(0xFF) << 56;
static const uint64_t P18AppearanceStyleMask = UINT64_C(0x3) << 54;
static const uint64_t P18AppearanceRGBMask = (UINT64_C(1) << 48) - 1;
static const uint64_t P18AppearanceSkipIOS18IconAssets = UINT64_C(1) << 5;
static const uint64_t P18AppearanceReservedMask = (UINT64_C(1) << 5) - 1;

int P18AppearanceStateToken(void) {
    static int token = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (notify_register_check(P18AppearanceNotificationName, &token) != NOTIFY_STATUS_OK) {
            token = -1;
        }
    });
    return token;
}

static uint16_t P18QuantizeTintComponent(CGFloat component) {
    return (uint16_t)llround(MIN(1, MAX(0, component)) * UINT16_MAX);
}

uint64_t P18EncodeAppearance(P18IconImageStyle style, UIColor *tint, BOOL usesIOS18IconAssets,
                             BOOL *valid) {
    if (valid) {
        *valid = NO;
    }
    if (style < P18IconImageStyleLight || style > P18IconImageStyleTinted) {
        return 0;
    }
    uint64_t state = P18AppearanceStateMagic | ((uint64_t)style << 54);
    if (!usesIOS18IconAssets)
        state |= P18AppearanceSkipIOS18IconAssets;
    if (style == P18IconImageStyleTinted) {
        CGFloat red, green, blue;
        if (![tint getRed:&red green:&green blue:&blue alpha:NULL] || !isfinite(red) ||
            !isfinite(green) || !isfinite(blue)) {
            return 0;
        }
        state |= (uint64_t)P18QuantizeTintComponent(red) << 38;
        state |= (uint64_t)P18QuantizeTintComponent(green) << 22;
        state |= (uint64_t)P18QuantizeTintComponent(blue) << 6;
    }
    if (valid) {
        *valid = YES;
    }
    return state;
}

BOOL P18DecodeAppearance(uint64_t state, P18IconImageStyle *style, UIColor **tint) {
    if ((state & P18AppearanceStateMagicMask) != P18AppearanceStateMagic ||
        (state & P18AppearanceReservedMask) != 0) {
        return NO;
    }
    P18IconImageStyle decodedStyle = (P18IconImageStyle)((state & P18AppearanceStyleMask) >> 54);
    if (decodedStyle > P18IconImageStyleTinted) {
        return NO;
    }
    uint64_t rgb = (state >> 6) & P18AppearanceRGBMask;
    UIColor *decodedTint = nil;
    if (decodedStyle == P18IconImageStyleTinted) {
        CGFloat red = (CGFloat)((rgb >> 32) & UINT16_MAX) / UINT16_MAX;
        CGFloat green = (CGFloat)((rgb >> 16) & UINT16_MAX) / UINT16_MAX;
        CGFloat blue = (CGFloat)(rgb & UINT16_MAX) / UINT16_MAX;
        decodedTint = [UIColor colorWithRed:red green:green blue:blue alpha:1.0];
    } else if (rgb != 0) {
        return NO;
    }
    if (style) {
        *style = decodedStyle;
    }
    if (tint) {
        *tint = decodedTint;
    }
    return YES;
}

BOOL P18AppearanceUsesIOS18IconAssets(uint64_t state) {
    return (state & P18AppearanceSkipIOS18IconAssets) == 0;
}

BOOL P18ReadCurrentIconStyle(P18IconImageStyle *style, UIColor **tint) {
    int token = P18AppearanceStateToken();
    uint64_t state = 0;
    return token >= 0 && notify_get_state(token, &state) == NOTIFY_STATUS_OK &&
           P18DecodeAppearance(state, style, tint);
}
