#import "P18ColorUtility.h"
#import <float.h>
#import <math.h>

static const CGFloat P18HueStops[][3] = {
    {0.9176, 0.2588, 0.2314}, {0.9608, 0.8824, 0.3333}, {0.4588, 0.9843, 0.5686},
    {0.4353, 0.9373, 0.9686}, {0.0392, 0.5490, 0.9608}, {0.7569, 0.3922, 0.9451},
    {1.0000, 0.2980, 0.2627},
};
static const CGFloat P18MinimumSampledTintLuminance = 0.45f;

static void P18RGBToHSL(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *l);

CGFloat P18TintSliderMaximumLuminance(void) {
    return 1.0;
}

static CGFloat P18Clamp01(CGFloat value) {
    return MIN(1.0, MAX(0.0, value));
}

static void P18RGBToHSL(CGFloat r, CGFloat g, CGFloat b, CGFloat *h, CGFloat *s, CGFloat *l) {
    CGFloat maxValue = MAX(r, MAX(g, b));
    CGFloat minValue = MIN(r, MIN(g, b));
    CGFloat delta = maxValue - minValue;
    *l = (maxValue + minValue) * 0.5;
    if (delta <= DBL_EPSILON) {
        *h = 0.0;
        *s = 0.0;
        return;
    }

    *s = delta / (1.0 - fabs(2.0 * *l - 1.0));
    if (maxValue == r) {
        *h = fmod((g - b) / delta, 6.0) / 6.0;
    } else if (maxValue == g) {
        *h = ((b - r) / delta + 2.0) / 6.0;
    } else {
        *h = ((r - g) / delta + 4.0) / 6.0;
    }
    if (*h < 0.0) {
        *h += 1.0;
    }
}

static CGFloat P18HueChannel(CGFloat p, CGFloat q, CGFloat t) {
    if (t < 0.0) {
        t += 1.0;
    }
    if (t > 1.0) {
        t -= 1.0;
    }
    if (t < 1.0 / 6.0) {
        return p + (q - p) * 6.0 * t;
    }
    if (t < 0.5) {
        return q;
    }
    if (t < 2.0 / 3.0) {
        return p + (q - p) * (2.0 / 3.0 - t) * 6.0;
    }
    return p;
}

static UIColor *P18HSLColor(CGFloat h, CGFloat s, CGFloat l) {
    h = h - floor(h);
    s = P18Clamp01(s);
    l = P18Clamp01(l);
    if (s == 0.0) {
        return [UIColor colorWithRed:l green:l blue:l alpha:1.0];
    }

    CGFloat q = l < 0.5 ? l * (1.0 + s) : l + s - l * s;
    CGFloat p = 2.0 * l - q;
    return [UIColor colorWithRed:P18HueChannel(p, q, h + 1.0 / 3.0)
                           green:P18HueChannel(p, q, h)
                            blue:P18HueChannel(p, q, h - 1.0 / 3.0)
                           alpha:1.0];
}

static BOOL P18ResolvedRGB(UIColor *color, UITraitCollection *traits, CGFloat *r, CGFloat *g,
                           CGFloat *b) {
    UIColor *resolved = [color resolvedColorWithTraitCollection:traits];
    if ([resolved getRed:r green:g blue:b alpha:NULL]) {
        return YES;
    }
    CGFloat white = 0.0;
    if ([resolved getWhite:&white alpha:NULL]) {
        *r = white;
        *g = white;
        *b = white;
        return YES;
    }
    *r = *g = *b = 1.0;
    return NO;
}

CGFloat P18TintSliderMinimumLuminance(UIColor *baseVariationColor, CGFloat styleLuminance,
                                      UITraitCollection *traitCollection) {
    CGFloat r, g, b, h, s, l;
    P18ResolvedRGB(baseVariationColor, traitCollection, &r, &g, &b);
    P18RGBToHSL(r, g, b, &h, &s, &l);
    CGFloat minimum = MAX(0.45, l);
    // Version 1 keeps the legacy luminance alongside the actual HSL value.
    CGFloat legacyLuminance = 2.0 - 4.0 * styleLuminance;
    return legacyLuminance < minimum && legacyLuminance >= 0.45 ? legacyLuminance : minimum;
}

static void P18RawHueColor(CGFloat position, CGFloat *r, CGFloat *g, CGFloat *b) {
    CGFloat scaled = P18Clamp01(position) * 6.0;
    NSUInteger index = MIN((NSUInteger)floor(scaled), 5U);
    CGFloat fraction = scaled - (CGFloat)index;
    *r = P18HueStops[index][0] + (P18HueStops[index + 1][0] - P18HueStops[index][0]) * fraction;
    *g = P18HueStops[index][1] + (P18HueStops[index + 1][1] - P18HueStops[index][1]) * fraction;
    *b = P18HueStops[index][2] + (P18HueStops[index + 1][2] - P18HueStops[index][2]) * fraction;
}

NSArray<UIColor *> *P18HueSliderColors(UITraitCollection *traitCollection) {
    (void)traitCollection;
    NSMutableArray<UIColor *> *colors = [NSMutableArray arrayWithCapacity:7];
    for (NSUInteger i = 0; i < 7; i++) {
        [colors addObject:[UIColor colorWithRed:P18HueStops[i][0]
                                          green:P18HueStops[i][1]
                                           blue:P18HueStops[i][2]
                                          alpha:1.0]];
    }
    return colors;
}

UIColor *P18TintBaseVariationColor(CGFloat hueVariation) {
    CGFloat r, g, b;
    P18RawHueColor((MIN(1.0, MAX(-1.0, hueVariation)) + 1.0) * 0.5, &r, &g, &b);
    return [UIColor colorWithRed:r green:g blue:b alpha:1.0];
}

CGFloat P18HueForColor(UIColor *color, UITraitCollection *traitCollection) {
    CGFloat r, g, b, h, s, l;
    P18ResolvedRGB(color, traitCollection, &r, &g, &b);
    P18RGBToHSL(r, g, b, &h, &s, &l);
    return h;
}

CGFloat P18HueVariationForHue(CGFloat hue) {
    BOOL crossedHueOrigin = NO;
    for (NSUInteger index = 0; index < 6; index++) {
        CGFloat startHue, endHue, saturation, luminance;
        P18RGBToHSL(P18HueStops[index][0], P18HueStops[index][1], P18HueStops[index][2], &startHue,
                    &saturation, &luminance);
        P18RGBToHSL(P18HueStops[index + 1][0], P18HueStops[index + 1][1], P18HueStops[index + 1][2],
                    &endHue, &saturation, &luminance);
        BOOL wraps = startHue >= endHue;
        crossedHueOrigin |= wraps;
        BOOL containsHue =
            wraps ? hue >= startHue && hue >= endHue : hue >= startHue && hue <= endHue;
        if (!containsHue)
            continue;
        CGFloat fraction = crossedHueOrigin ? (hue + (startHue > hue ? 1.0 : 0.0) - startHue) /
                                                  (endHue + 1.0 - startHue)
                                            : (hue - startHue) / (endHue - startHue);
        return ((CGFloat)index + fraction) / 3.0 - 1.0;
    }
    return -1.0;
}

UIColor *P18TintColorForHSL(CGFloat hue, CGFloat saturation, CGFloat luminance) {
    return P18HSLColor(hue, saturation, luminance);
}

CGFloat P18LuminanceForColor(UIColor *color, UITraitCollection *traitCollection) {
    CGFloat r, g, b, h, s, l;
    P18ResolvedRGB(color, traitCollection, &r, &g, &b);
    P18RGBToHSL(r, g, b, &h, &s, &l);
    return MIN(P18TintSliderMaximumLuminance(), MAX(0.0, l));
}

CGFloat P18SampledTintLuminanceForColor(UIColor *color, UITraitCollection *traitCollection) {
    return MAX(P18MinimumSampledTintLuminance, P18LuminanceForColor(color, traitCollection));
}

CGFloat P18SaturationForColor(UIColor *color, UITraitCollection *traitCollection) {
    CGFloat r, g, b, h, s, l;
    P18ResolvedRGB(color, traitCollection, &r, &g, &b);
    P18RGBToHSL(r, g, b, &h, &s, &l);
    return s;
}
