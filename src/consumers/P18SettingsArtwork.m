#import "P18SettingsArtwork.h"

#import "P18ConsumerIcons.h"
#import "P18SettingsDiskCache.h"
#import "P18SettingsIconSources.h"
#import "P18SettingsIconPreparation.h"
#import "P18SettingsStorageCells.h"
#import "../icons/P18ApplicationIconAssets.h"
#import "../icons/P18PreferencePaneArtwork.h"
#import "../icons/P18SystemIconAssets.h"
#import "../customization/P18PublishedAppearance.h"
#import "../customization/P18TweakPreferences.h"
#import "../private/P18IconConsumers.h"

#import <objc/runtime.h>

@interface P18SettingsArtwork ()
@property (nonatomic, strong) UIImage *providedImage;
@property (nonatomic, strong) UIImage *source;
@property (nonatomic) BOOL usesBundledSource;
@property (nonatomic) BOOL allowsBundledAppArtwork;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, strong) UIImage *renderedImage;
@property (nonatomic, strong) P18PublishedAppearance *renderedAppearance;
@property (nonatomic, strong) NSOperation *preparation;
@property (nonatomic, strong) P18PublishedAppearance *requestedAppearance;
@property (nonatomic) BOOL retryWhenActive;
- (void)cancelPreparation;
- (void)applyToCell:(PSTableCell *)cell needsPlaceholder:(BOOL)needsPlaceholder;
@end
static NSString *P18SettingsAppIDProperty;
static char P18SettingsArtworkKey;
static char P18SettingsRequestTraitsKey;
static IMP P18SettingsSetIconImplementation;

typedef struct P18SettingsRefreshContext {
    __unsafe_unretained PSTableCell *cell;
    __unsafe_unretained PSSpecifier *specifier;
    struct P18SettingsRefreshContext *previous;
} P18SettingsRefreshContext;

static _Thread_local P18SettingsRefreshContext *P18SettingsCurrentRefresh;

static BOOL P18SettingsImagesMatch(UIImage *first, UIImage *second) {
    return first == second ||
           (first.CGImage && first.CGImage == second.CGImage &&
            CGSizeEqualToSize(first.size, second.size) && first.scale == second.scale &&
            first.imageOrientation == second.imageOrientation &&
            first.renderingMode == second.renderingMode);
}

static NSHashTable<PSTableCell *> *P18SettingsVisibleCells(void) {
    static NSHashTable<PSTableCell *> *cells;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cells = [NSHashTable weakObjectsHashTable];
    });
    return cells;
}

static PSSpecifier *P18SettingsSpecifier(PSTableCell *cell) {
    for (P18SettingsRefreshContext *context = P18SettingsCurrentRefresh; context;
         context = context->previous) {
        if (context->cell == cell)
            return context->specifier;
    }
    return cell.specifier;
}

static NSString *P18SettingsIdentifier(PSTableCell *cell) {
    PSSpecifier *specifier = P18SettingsSpecifier(cell);
    id value = [specifier propertyForKey:P18SettingsAppIDProperty];
    return [value isKindOfClass:NSString.class] && [value length]
               ? value
               : (P18SettingsIconIdentifierForSpecifier(specifier)
                      ?: P18SettingsPreferenceIconIdentifier(specifier));
}

static UIImage *P18SettingsUnstyledSource(PSTableCell *cell, P18SettingsArtwork *artwork) {
    UIImage *placeholder = cell.blankIcon;
    UIImage *provided = artwork.providedImage;
    if (provided.CGImage && !P18SettingsImagesMatch(provided, placeholder))
        return provided;

    PSSpecifier *specifier = P18SettingsSpecifier(cell);
    UIImage *native = P18StorageCellArtwork(cell) ?: [specifier propertyForKey:@"iconImage"];
    if ([native isKindOfClass:UIImage.class] && native.CGImage &&
        !P18SettingsImagesMatch(native, placeholder))
        return native;
    return artwork.source;
}

static UIImage *P18BundledTableImage(NSString *identifier, P18IconImageStyle style, CGFloat scale) {
    if ([identifier isEqualToString:P18OwnSettingsRowIdentifier])
        return P18PreferencePaneSettingsRowIcon(style, nil, scale);
    return [P18SystemIconAssets settingsIconForType:identifier style:style scale:scale];
}

static UIImage *P18SettingsBundledSource(NSString *identifier, CGFloat scale) {
    UIImage *baseline = P18BundledTableImage(identifier, P18IconImageStyleLight, scale);
    if ([identifier isEqualToString:P18OwnSettingsRowIdentifier])
        return baseline;
    if (!baseline || (!P18IsSystemGraphicType(identifier) &&
                      [P18ApplicationIconAssets hasAlternateIconForBundleIdentifier:identifier]))
        return nil;
    return baseline;
}

static UIImage *P18SettingsTableSource(UIImage *image, NSString *identifier, CGFloat scale) {
    // StorageSettings can wrap an 87 px table icon at @1x, while Battery and
    // Preferences request the same TableUI slot at 29 pt @3x.
    CGImageRef pixels = image.CGImage;
    if (!pixels || image.scale == scale || (scale != 2 && scale != 3) ||
        CGImageGetWidth(pixels) != (size_t)(29 * scale) ||
        CGImageGetHeight(pixels) != CGImageGetWidth(pixels) || image.isSymbolImage ||
        image.images.count || P18IsSystemGraphicType(identifier) ||
        [identifier hasPrefix:P18PreferenceIconPrefix])
        return image;
    return [[UIImage imageWithCGImage:pixels scale:scale orientation:image.imageOrientation]
        imageWithRenderingMode:image.renderingMode];
}

static void P18SetSettingsArtwork(PSTableCell *cell, UIImage *image) {
    if (P18SetStorageCellArtwork(cell, image))
        return;
    UIListContentConfiguration *configuration = (id)cell.contentConfiguration;
    if ([configuration isKindOfClass:UIListContentConfiguration.class] && configuration.image) {
        if (!P18SettingsImagesMatch(configuration.image, image)) {
            UIListContentConfiguration *updated = [configuration copy];
            updated.image = image;
            cell.contentConfiguration = updated;
        }
        return;
    }
    UIImage *displayed = cell.iconImageView.image;
    if (P18SettingsImagesMatch(displayed, image)) {
        return;
    }
    ((void (*)(id, SEL, UIImage *))P18SettingsSetIconImplementation)(cell, @selector(setIcon:),
                                                                     image);
}

static BOOL P18SettingsMayUseBundledAppArtwork(NSString *identifier) {
    return [identifier hasPrefix:@"com.apple."] && !P18IsSystemGraphicType(identifier);
}

static void P18RefreshSettingsArtwork(PSTableCell *cell) {
    P18SettingsArtwork *artwork = objc_getAssociatedObject(cell, &P18SettingsArtworkKey);
    if (artwork && [artwork.identifier isEqualToString:P18SettingsIdentifier(cell)]) {
        BOOL allowsBundledAppArtwork =
            P18SettingsMayUseBundledAppArtwork(artwork.identifier) && P18IOS18IconAssetsAreActive();
        if (artwork.allowsBundledAppArtwork == allowsBundledAppArtwork) {
            [artwork applyToCell:cell needsPlaceholder:NO];
        } else {
            [cell setIcon:artwork.providedImage];
        }
        return;
    }
    // A built-in plugin can supply its icon before Settings finishes binding
    // its top-level specifier. Resolve it again once that binding is complete.
    PSSpecifier *specifier = P18SettingsSpecifier(cell);
    NSString *identifier = P18SettingsIdentifier(cell);
    if (identifier) {
        id source = P18StorageCellArtwork(cell) ?: [specifier propertyForKey:@"iconImage"];
        if (!source)
            source = P18SettingsBundledSource(identifier, cell.traitCollection.displayScale);
        if ([source isKindOfClass:UIImage.class]) {
            [cell setIcon:source];
        } else if (!P18SettingsIconStylingEnabledForIdentifier(identifier)) {
            // A disk-cache hit can precede the lazy provider's first real image.
            P18SetSettingsArtwork(cell, cell.blankIcon);
        }
    }
}

BOOL P18HandleSettingsIcon(PSTableCell *cell, UIImage *icon) {
    if (!NSThread.isMainThread)
        return NO;
    NSString *identifier = P18SettingsIdentifier(cell);
    BOOL allowsBundledAppArtwork =
        P18SettingsMayUseBundledAppArtwork(identifier) && P18IOS18IconAssetsAreActive();
    P18SettingsArtwork *artwork = objc_getAssociatedObject(cell, &P18SettingsArtworkKey);
    if (artwork && artwork.allowsBundledAppArtwork != allowsBundledAppArtwork) {
        [artwork cancelPreparation];
        objc_setAssociatedObject(cell, &P18SettingsArtworkKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        artwork = nil;
    }
    UIImage *placeholder = identifier && icon.CGImage ? cell.blankIcon : nil;
    BOOL isPlaceholder = placeholder && P18SettingsImagesMatch(icon, placeholder);
    UIImage *baseline =
        isPlaceholder ? P18SettingsBundledSource(identifier, cell.traitCollection.displayScale)
                      : nil;
    if (isPlaceholder && !P18SettingsIconStylingEnabledForIdentifier(identifier)) {
        UIImage *native =
            P18StorageCellArtwork(cell) ?: [P18SettingsSpecifier(cell) propertyForKey:@"iconImage"];
        if ([native isKindOfClass:UIImage.class] && native.CGImage &&
            !P18SettingsImagesMatch(native, placeholder))
            return P18HandleSettingsIcon(cell, native);
        if ([artwork.identifier isEqualToString:identifier]) {
            [artwork applyToCell:cell needsPlaceholder:NO];
            return YES;
        }
        if (baseline) {
            P18SetSettingsArtwork(cell, baseline);
            return YES;
        }
        return NO;
    }
    if (isPlaceholder && !baseline) {
        if ([artwork.identifier isEqualToString:identifier]) {
            [artwork applyToCell:cell needsPlaceholder:NO];
            return YES;
        }
        P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
        UIImage *reference =
            P18SettingsTableSource(placeholder, identifier, cell.traitCollection.displayScale);
        UIImage *image =
            appearance ? [P18SettingsDiskCache.sharedCache entryForIdentifier:identifier
                                                                   appearance:appearance
                                                               referenceImage:reference
                                                                       traits:cell.traitCollection]
                             .image
                       : nil;
        if (image) {
            objc_setAssociatedObject(cell, &P18SettingsArtworkKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            P18SetSettingsArtwork(cell, image);
            return YES;
        }
    }
    if (!identifier || !icon.CGImage || (isPlaceholder && !baseline)) {
        objc_setAssociatedObject(cell, &P18SettingsArtworkKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return NO;
    }

    BOOL newIcon = ![artwork.identifier isEqualToString:identifier];
    if (newIcon || !P18SettingsImagesMatch(artwork.providedImage, icon)) {
        baseline =
            baseline ?: P18SettingsBundledSource(identifier, cell.traitCollection.displayScale);
        if (!newIcon && baseline && P18SettingsImagesMatch(artwork.source, baseline)) {
            // The native lazy provider replaced its placeholder; the iOS 18
            // source for this particular row was already known.
            artwork.providedImage = icon;
            [artwork applyToCell:cell needsPlaceholder:NO];
            return YES;
        }
        [artwork cancelPreparation];
        artwork = [P18SettingsArtwork new];
        // Keep the cell's image for configuration/reuse checks. The native
        // iOS 18 table source uses display scale even for a 2x iOS 16 image.
        artwork.providedImage = icon;
        artwork.usesBundledSource = baseline != nil;
        artwork.allowsBundledAppArtwork = allowsBundledAppArtwork;
        artwork.source =
            baseline ?: P18SettingsTableSource(icon, identifier, cell.traitCollection.displayScale);
        artwork.identifier = identifier;
        objc_setAssociatedObject(cell, &P18SettingsArtworkKey, artwork,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
        BOOL needsRender =
            P18SettingsIconStylingEnabledForIdentifier(identifier) &&
            (appearance.style == P18IconImageStyleTinted ||
             (appearance.style == P18IconImageStyleDark &&
              (!baseline || !P18BundledTableImage(identifier, appearance.style,
                                                  cell.traitCollection.displayScale))));
        P18SettingsCachedIcon *cached =
            needsRender ? [P18SettingsDiskCache.sharedCache entryForIdentifier:identifier
                                                                    appearance:appearance
                                                                referenceImage:artwork.source
                                                                        traits:cell.traitCollection]
                        : nil;
        if (cached) {
            artwork.renderedAppearance = appearance;
            artwork.renderedImage = cached.image;
            __weak PSTableCell *weakCell = cell;
            [P18SettingsDiskCache.sharedCache
                validateEntry:cached
                       source:artwork.source
                   completion:^(BOOL matches) {
                       if (matches)
                           return;
                       PSTableCell *current = weakCell;
                       if (objc_getAssociatedObject(current, &P18SettingsArtworkKey) != artwork ||
                           artwork.renderedAppearance != appearance)
                           return;
                       artwork.renderedAppearance = nil;
                       artwork.renderedImage = nil;
                       [artwork applyToCell:current needsPlaceholder:NO];
                   }];
        }
    }
    if (cell.window) {
        [P18SettingsVisibleCells() addObject:cell];
    }
    [artwork applyToCell:cell
        needsPlaceholder:newIcon || !(P18StorageCellArtwork(cell) ?: cell.imageView.image)];
    return YES;
}
@implementation P18SettingsArtwork

- (void)cancelPreparation {
    [self.preparation cancel];
    self.preparation = nil;
    self.requestedAppearance = nil;
}

- (void)dealloc {
    [_preparation cancel];
}

- (void)applyToCell:(PSTableCell *)cell needsPlaceholder:(BOOL)needsPlaceholder {
    if (![self.identifier isEqualToString:P18SettingsIdentifier(cell)])
        return;

    P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
    BOOL appearanceEnabled = P18SettingsIconStylingEnabledForIdentifier(self.identifier);
    if (self.preparation && (!appearanceEnabled || self.requestedAppearance != appearance))
        [self cancelPreparation];
    self.retryWhenActive = NO;
    if (!appearanceEnabled || !appearance || appearance.style == P18IconImageStyleLight) {
        UIImage *source = appearanceEnabled ? self.source : P18SettingsUnstyledSource(cell, self);
        if (source)
            P18SetSettingsArtwork(cell, source);
        return;
    }
    if (self.renderedAppearance == appearance && self.renderedImage) {
        P18SetSettingsArtwork(cell, self.renderedImage);
        return;
    }
    // Both PNGs are already final table artwork. A cold Dark row can display
    // its image even while the rendering queue is busy preparing tinted icons.
    if (self.usesBundledSource && appearance.style == P18IconImageStyleDark) {
        UIImage *dark = P18BundledTableImage(self.identifier, P18IconImageStyleDark,
                                             cell.traitCollection.displayScale);
        if (dark) {
            self.renderedAppearance = appearance;
            self.renderedImage = dark;
            P18SetSettingsArtwork(cell, dark);
            return;
        }
    }
    if (needsPlaceholder)
        P18SetSettingsArtwork(cell, cell.blankIcon);
    if (!cell.window || self.preparation)
        return;

    __weak PSTableCell *weakCell = cell;
    __weak P18SettingsArtwork *weakArtwork = self;
    __block __weak NSOperation *request;
    self.requestedAppearance = appearance;
    self.preparation = P18PrepareSettingsRowIcon(
        self.source, self.identifier, cell.traitCollection, appearance, self.usesBundledSource,
        ^(UIImage *image) {
            PSTableCell *currentCell = weakCell;
            P18SettingsArtwork *current = weakArtwork;
            if (!current || !request || current.preparation != request)
                return;
            current.preparation = nil;
            current.requestedAppearance = nil;
            if (!currentCell.window || appearance != P18ReadPublishedAppearance() ||
                objc_getAssociatedObject(currentCell, &P18SettingsArtworkKey) != current ||
                ![current.identifier isEqualToString:P18SettingsIdentifier(currentCell)])
                return;
            if (!P18SettingsIconStylingEnabledForIdentifier(current.identifier)) {
                [current applyToCell:currentCell needsPlaceholder:NO];
                return;
            }
            if (!image) {
                // Metal can be unavailable while Preferences is inactive. Keep
                // the row identifiable and leave the themed cache untouched.
                current.retryWhenActive = YES;
                P18SetSettingsArtwork(currentCell, current.source);
                return;
            }
            current.renderedImage = image;
            current.renderedAppearance = appearance;
            P18SetSettingsArtwork(currentCell, image);
        });
    request = self.preparation;
}

+ (void)configureAppIDProperty:(NSString *)property nativeSetterImplementation:(IMP)implementation {
    P18SettingsAppIDProperty = [property copy];
    P18SettingsSetIconImplementation = implementation;
}

+ (UITraitCollection *)requestTraitsForCell:(PSTableCell *)cell {
    return objc_getAssociatedObject(cell, &P18SettingsRequestTraitsKey);
}

+ (void)refreshCell:(PSTableCell *)cell
              withSpecifier:(PSSpecifier *)specifier
    performingNativeRefresh:(dispatch_block_t)nativeRefresh {
    P18SettingsRefreshContext context = {cell, specifier, P18SettingsCurrentRefresh};
    objc_setAssociatedObject(cell, &P18SettingsRequestTraitsKey, cell.traitCollection,
                             OBJC_ASSOCIATION_RETAIN);
    P18SettingsCurrentRefresh = &context;
    @try {
        nativeRefresh();
        if (cell.window)
            P18RefreshSettingsArtwork(cell);
    } @finally {
        P18SettingsCurrentRefresh = context.previous;
    }
}

+ (UIImage *)prepareLazyIcon:(UIImage *)icon
                  identifier:(NSString *)identifier
                      traits:(UITraitCollection *)traits {
    if (!icon.CGImage || !identifier.length ||
        !P18SettingsIconStylingEnabledForIdentifier(identifier))
        return icon;
    P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
    if (!traits || !appearance || appearance.style == P18IconImageStyleLight)
        return icon;
    UIImage *baseline = P18SettingsBundledSource(identifier, traits.displayScale);
    if (baseline && appearance.style == P18IconImageStyleDark &&
        [P18SystemIconAssets settingsIconForType:identifier
                                           style:appearance.style
                                           scale:traits.displayScale])
        return icon;
    UIImage *source = baseline ?: P18SettingsTableSource(icon, identifier, traits.displayScale);
    if (![P18SettingsDiskCache.sharedCache entryForIdentifier:identifier
                                                   appearance:appearance
                                               referenceImage:source
                                                       traits:traits]) {
        // Preferences resolves lazy app icons on its worker. Populate the same
        // rendering cache setIcon: reads before that worker delivers the source.
        P18PrepareSettingsIcon(source, identifier, traits, appearance);
    }
    return icon;
}

+ (void)didMoveToWindow:(PSTableCell *)cell {
    if (cell.window) {
        P18ObserveStorageCell(cell);
        [P18SettingsVisibleCells() addObject:cell];
        P18RefreshSettingsArtwork(cell);
        return;
    }
    P18SettingsArtwork *artwork = objc_getAssociatedObject(cell, &P18SettingsArtworkKey);
    [artwork cancelPreparation];
    [P18SettingsVisibleCells() removeObject:cell];
}

+ (void)prepareForReuse:(PSTableCell *)cell {
    objc_setAssociatedObject(cell, &P18SettingsArtworkKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [P18SettingsVisibleCells() removeObject:cell];
}

+ (id<UIContentConfiguration>)contentConfiguration:(id<UIContentConfiguration>)configuration
                                              cell:(PSTableCell *)cell {
    UIListContentConfiguration *list = (id)configuration;
    P18SettingsArtwork *artwork = objc_getAssociatedObject(cell, &P18SettingsArtworkKey);
    if (![list isKindOfClass:UIListContentConfiguration.class] || !artwork.source ||
        !P18SettingsImagesMatch(list.image, artwork.providedImage) ||
        ![artwork.identifier isEqualToString:P18SettingsIdentifier(cell)])
        return configuration;

    P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
    if (!appearance)
        return configuration;
    UIListContentConfiguration *updated = [list copy];
    if (!P18SettingsIconStylingEnabledForIdentifier(artwork.identifier))
        updated.image = P18SettingsUnstyledSource(cell, artwork) ?: list.image;
    else if (appearance.style == P18IconImageStyleLight || artwork.retryWhenActive)
        updated.image = artwork.source;
    else
        updated.image = artwork.renderedAppearance == appearance && artwork.renderedImage
                            ? artwork.renderedImage
                            : cell.blankIcon;
    return updated;
}

+ (void)installObservers {
    [NSNotificationCenter.defaultCenter
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                     queue:NSOperationQueue.mainQueue
                usingBlock:^(__unused NSNotification *note) {
                    for (PSTableCell *cell in P18SettingsVisibleCells().allObjects) {
                        P18SettingsArtwork *artwork =
                            objc_getAssociatedObject(cell, &P18SettingsArtworkKey);
                        if (artwork.retryWhenActive)
                            [artwork applyToCell:cell needsPlaceholder:NO];
                    }
                }];
    __block BOOL usesIOS18IconAssets = P18IOS18IconAssetsAreActive();
    P18ObservePublishedAppearance(^{
        dispatch_async(dispatch_get_main_queue(), ^{
            BOOL usesAssets = P18IOS18IconAssetsAreActive();
            BOOL artworkSourceChanged = usesAssets != usesIOS18IconAssets;
            usesIOS18IconAssets = usesAssets;
            for (PSTableCell *cell in P18SettingsVisibleCells().allObjects) {
                BOOL hasArtwork = objc_getAssociatedObject(cell, &P18SettingsArtworkKey) != nil;
                PSSpecifier *specifier =
                    artworkSourceChanged && !hasArtwork &&
                            P18SettingsMayUseBundledAppArtwork(P18SettingsIdentifier(cell))
                        ? P18SettingsSpecifier(cell)
                        : nil;
                if (specifier) {
                    // A placeholder can display a disk hit before the native icon arrives.
                    [cell refreshCellContentsWithSpecifier:specifier];
                } else {
                    P18RefreshSettingsArtwork(cell);
                }
            }
        });
    });
    P18ObserveTweakIconStylingPreference(^{
        for (PSTableCell *cell in P18SettingsVisibleCells().allObjects) {
            if ([P18SettingsIdentifier(cell) hasPrefix:P18PreferenceIconPrefix])
                P18RefreshSettingsArtwork(cell);
        }
    });
}

@end
