#import "P18IconSize.h"
#import "../../private/SpringBoardHome.h"

#import <math.h>

static CGFloat P18RoundToScale(CGFloat value, CGFloat scale) {
    return round(value * scale) / scale;
}

static void P18ApplyPhoneLayoutMetrics(SBIconListGridLayoutConfiguration *configuration,
                                       NSUInteger profile, NSString *location, BOOL large) {
    // iOS 18.0 phone profiles. Each pair contains the Small and Large values.
    static const struct {
        CGFloat largeRootInset, dockInset[2], height[2], radius[2], padding[2];
    } metrics[] = {
        [0] = {9, {19, 9}, {96, 96}, {-1, -1}, {0, 0}},
        [1] = {17, {27, 17}, {96, 96}, {-1, -1}, {0, 0}},
        [2] = {25, {35, 25}, {96, 96}, {-1, -1}, {0, 0}},
        [3] = {17, {27, 17}, {104, 104}, {30.5, 30.5}, {10, 10}},
        [4] = {9, {19, 9}, {87, 87}, {26.33, 26.33}, {7, 7}},
        [5] = {22, {32, 22}, {116, 116}, {34.4, 34.4}, {12, 12}},
        [6] = {17, {27, 17}, {104, 104}, {30.5, 30.5}, {10, 10}},
        [7] = {22, {32, 22}, {116, 116}, {34.4, 34.4}, {12, 12}},
        [8] = {17, {27, 17}, {104, 104}, {30.5, 30.5}, {10, 10}},
        [9] = {17, {27, 17}, {104, 104}, {34, 34}, {10, 10}},
        [10] = {9, {21, 12}, {86, 86}, {27.33, 28.33}, {8, 8}},
        [11] = {20, {30, 20}, {108, 106}, {35.33, 35.33}, {12, 12}},
        [12] = {9, {21, 12}, {86, 86}, {28.67, 29.67}, {8, 8}},
        [13] = {25, {35, 25}, {120, 120}, {39.33, 39.33}, {14, 14}},
        [14] = {17, {27, 17}, {105, 105}, {37.67, 37.67}, {9, 9}},
        [15] = {17, {27, 17}, {104, 104}, {34, 34}, {10, 10}},
        [16] = {9, {21, 12}, {86, 86}, {27.33, 28.33}, {8, 8}},
        [17] = {20, {30, 20}, {108, 106}, {35.33, 35.33}, {12, 12}},
        [18] = {9, {21, 12}, {86, 86}, {28.67, 29.67}, {8, 8}},
        [19] = {25, {35, 25}, {120, 120}, {39.33, 39.33}, {14, 14}},
        [20] = {17, {27, 17}, {105, 105}, {37.67, 37.67}, {9, 9}},
        [21] = {23, {33, 26}, {110, 106}, {41, 42}, {12, 12}},
        [22] = {15, {21, 22}, {86, 96}, {34.67, 36.67}, {8, 10}},
        [23] = {25, {35, 25}, {120, 120}, {41, 41}, {14, 14}},
        [24] = {17, {27, 17}, {105, 105}, {39, 39}, {9, 9}},
    };
    BOOL dock = [location isEqualToString:@"SBIconLocationDock"];
    BOOL root = [location isEqualToString:@"SBIconLocationRoot"] ||
                [location isEqualToString:@"SBIconLocationRootWithWidgets"];
    if (dock || root) {
        UIEdgeInsets insets = configuration.portraitLayoutInsets;
        if (dock) {
            insets.left = insets.right = metrics[profile].dockInset[large];
        } else if (large) {
            insets.left = insets.right = metrics[profile].largeRootInset;
        } else if (profile >= 3) {
            // On 22H374 the Small root grid shifts up by ten points while
            // its usable height and native horizontal insets stay the same.
            insets.top -= 10.0;
            insets.bottom += 10.0;
        }
        configuration.portraitLayoutInsets = insets;
    }
    if (large && [location isEqualToString:@"SBIconLocationFolder"]) {
        // Large Folder insets from the 22H374 phone provider matrix.
        static const CGFloat largeFolderInset[] = {
            10,       53.0 / 3, 80.0 / 3, 19, 10, 22, 19,       22, 53.0 / 3, 19, 10,       22, 10,
            74.0 / 3, 19,       19,       10, 22, 10, 74.0 / 3, 19, 21,       14, 76.0 / 3, 19};
        CGFloat border = largeFolderInset[profile];
        UIEdgeInsets insets = configuration.portraitLayoutInsets;
        insets.top = insets.left = insets.right = border;
        configuration.portraitLayoutInsets = insets;
    }
    SBHRootFolderVisualConfiguration *visual = configuration.rootFolderVisualConfiguration;
    visual.dockViewHeight = metrics[profile].height[large];
    if (metrics[profile].radius[large] >= 0.0) {
        visual.dockBackgroundViewCornerRadius = metrics[profile].radius[large];
    }
    CGFloat padding = metrics[profile].padding[large];
    UIEdgeInsets background = profile < 3 ? UIEdgeInsetsMake(4.0, 0.0, 0.0, 0.0)
                                          : UIEdgeInsetsMake(0.0, padding, padding, padding);
    if (large) {
        // SpringBoard positions the edge highlight using the list insets.
        // Keep the full-width dock's background aligned with that edge in Large.
        if (profile >= 3) {
            background.top -= 2.5;
        }
        background.left -= 2.5;
        background.bottom -= 2.0;
        background.right -= 2.0;
    }
    visual.dockBackgroundViewInsets = background;
    visual.dockListViewInsets = profile < 3 ? UIEdgeInsetsMake(4.0, 0.0, 0.0, 0.0)
                                            : UIEdgeInsetsMake(0.0, 0.0, padding, 0.0);
}

SBIconListGridLayout *P18LayoutByApplyingIconSize(SBHDefaultIconListLayoutProvider *provider,
                                                  SBIconListGridLayout *layout,
                                                  NSString *location) {
    BOOL large = ([provider layoutOptionsForIconLocation:location] & 0x10) != 0;
    // Phone profile values 0...24 have matching meanings in iOS 16 and iOS 18.
    // iPad profiles already select their large size bucket through native option 0x8.
    static const CGFloat phoneDeltas[] = {12, 12, 11, 11, 12, 12, 11, 12, 12, 11, 12, 11, 12,
                                          12, 11, 11, 12, 11, 12, 12, 11, 11, 6,  12, 11};
    unsigned long long profile = provider.screenType;
    if (profile >= sizeof(phoneDeltas) / sizeof(phoneDeltas[0])) {
        return layout;
    }
    SBIconListGridLayoutConfiguration *configuration = [layout.layoutConfiguration copy];
    P18ApplyPhoneLayoutMetrics(configuration, profile, location, large);
    if (!large) {
        if (profile == 21) {
            // ExtraLarge keeps its separate 338-point metric in iOS 18.
            for (unsigned long long sizeClass = 2; sizeClass <= 5; sizeClass++) {
                SBIconImageInfo widget = [configuration iconImageInfoForGridSizeClass:sizeClass];
                if (sizeClass != 4 && widget.size.width == 338.0) {
                    widget.size.width = 339.0;
                    [configuration setIconImageInfo:widget forGridSizeClass:sizeClass];
                }
            }
        }
        return [[[layout class] alloc] initWithLayoutConfiguration:configuration];
    }
    SBIconImageInfo info = configuration.iconImageInfo;
    CGFloat originalWidth = info.size.width;
    CGFloat delta = phoneDeltas[profile];
    info.size.width += delta;
    info.size.height += delta;
    info.continuousCornerRadius = info.size.width == 76.0 ? 17.125 : info.size.width * 0.225;
    configuration.iconImageInfo = info;

    for (unsigned long long sizeClass = 1; sizeClass <= 5; sizeClass++) {
        SBIconImageInfo widgetInfo = [configuration iconImageInfoForGridSizeClass:sizeClass];
        if (widgetInfo.size.width <= 0.0 || widgetInfo.size.height <= 0.0 ||
            widgetInfo.scale <= 0.0) {
            continue;
        }
        if (profile == 11 || profile == 17 || profile == 21 || profile == 22) {
            // These profiles have separate label-free widget metrics in iOS 18.
            BOOL zoomed = profile == 22;
            CGFloat small = zoomed ? 138.0 : 165.0;
            CGFloat wide = zoomed ? 290.0 : 349.0;
            CGFloat tall = zoomed ? 487.0 : 571.0;
            widgetInfo.size = CGSizeMake(sizeClass == 1 ? small : wide,
                                         sizeClass <= 2 ? small : (sizeClass == 5 ? tall : wide));
        } else {
            CGFloat widgetDelta = P18RoundToScale(6.666666666666667, widgetInfo.scale);
            widgetInfo.size.width += widgetDelta;
            widgetInfo.size.height += widgetDelta;
        }
        [configuration setIconImageInfo:widgetInfo forGridSizeClass:sizeClass];
    }

    SBHFolderIconVisualConfiguration *folder = [configuration.folderIconVisualConfiguration copy];
    if (folder && originalWidth > 0.0 && info.scale > 0.0) {
        CGFloat ratio = info.size.width / originalWidth;
        CGSize cellSize = folder.gridCellSize;
        CGSize spacing = folder.gridCellSpacing;
        folder.gridCellSize = CGSizeMake(P18RoundToScale(cellSize.width * ratio, info.scale),
                                         P18RoundToScale(cellSize.height * ratio, info.scale));
        folder.gridCellSpacing = CGSizeMake(P18RoundToScale(spacing.width * ratio, info.scale),
                                            P18RoundToScale(spacing.height * ratio, info.scale));
        configuration.folderIconVisualConfiguration = folder;
    }
    // iOS 16 returns SBIconListFlowExtendedLayout. Preserve its spacing methods;
    // the base grid layout makes the Root view fall back to a fixed Dock gap.
    return [[[layout class] alloc] initWithLayoutConfiguration:configuration];
}
