#import "P18ConsumerIcons.h"
#import "../customization/P18AppearanceNotification.h"
#import "../customization/P18PublishedAppearance.h"
#import "../private/P18IconConsumers.h"

#import <objc/runtime.h>
#import <signal.h>
#import <string.h>
#import <unistd.h>

static char P18ShareContentAppearanceKey;
static char P18ShareCellArtworkKey;
static IMP P18ShareSetCellImageImplementation;
static BOOL P18HasHostedShareProvider;
static _Thread_local BOOL P18LoadingLegacyRecipientBadge;
static _Thread_local BOOL P18LoadingNearbyAirDropBadge;

@interface P18ShareImageRecord : NSObject
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic) BOOL graphic;
@property (nonatomic) BOOL table;
@end
@implementation P18ShareImageRecord
@end

@interface P18ShareCellArtwork : NSObject
@property (nonatomic, strong) P18ShareImageRecord *record;
@end
@implementation P18ShareCellArtwork
@end

@interface P18ShareImageViewArtwork : P18ShareCellArtwork
@property (nonatomic, weak) UIImageView *imageView;
@property (nonatomic, strong) UIImage *displayedImage;
@end
@implementation P18ShareImageViewArtwork
@end

static NSMutableDictionary<NSValue *, P18ShareImageRecord *> *P18ShareImageRecords(void) {
    static NSMutableDictionary<NSValue *, P18ShareImageRecord *> *records;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ records = [NSMutableDictionary new]; });
    return records;
}

static void P18StoreShareImageRecord(P18ShareImageRecord *record) {
    static NSMutableOrderedSet<NSValue *> *order;
    NSMutableDictionary<NSValue *, P18ShareImageRecord *> *records = P18ShareImageRecords();
    NSValue *key = [NSValue valueWithPointer:(const void *)record.image.CGImage];
    @synchronized(records) {
        if (!order) order = [NSMutableOrderedSet new];
        // UIKit can reuse CGImages after a lock even if NSCache evicts the tags.
        // Retaining the source also prevents its CGImage address from being reused.
        [order removeObject:key];
        [order addObject:key];
        records[key] = record;
        if (order.count > 64) {
            [records removeObjectForKey:order.firstObject];
            [order removeObjectAtIndex:0];
        }
    }
}

static NSHashTable<UIShareGroupActivityCell *> *P18ShareCells(void) {
    static NSHashTable<UIShareGroupActivityCell *> *cells;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cells = [NSHashTable weakObjectsHashTable]; });
    return cells;
}

static NSHashTable<UIView *> *P18ShareImageViewCells(void) {
    static NSHashTable *cells;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cells = [NSHashTable weakObjectsHashTable]; });
    return cells;
}

static P18ShareImageRecord *P18ShareRecordForImage(UIImage *image) {
    if (![image isKindOfClass:UIImage.class]) {
        return nil;
    }
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) {
        return nil;
    }
    NSMutableDictionary<NSValue *, P18ShareImageRecord *> *records = P18ShareImageRecords();
    @synchronized(records) {
        P18ShareImageRecord *record = records[[NSValue valueWithPointer:(const void *)cgImage]];
        return record.image.CGImage == cgImage ? record : nil;
    }
}

static void P18TagShareImage(UIImage *image, NSString *identifier, BOOL graphic, BOOL table) {
    if (![image isKindOfClass:UIImage.class] || !image.CGImage || !identifier.length) {
        return;
    }
    P18ShareImageRecord *record = [P18ShareImageRecord new];
    record.image = image;
    record.identifier = identifier;
    record.graphic = graphic;
    record.table = table;
    P18StoreShareImageRecord(record);
    // The provider returns before the collection view constructs its cells.
    P18ConsumerDestinationIcon(image, identifier, graphic, table, nil, NULL);
}

static void P18ApplyShareCellArtwork(UIShareGroupActivityCell *cell,
                                    P18ShareCellArtwork *artwork, BOOL newImage) {
    if (!cell || !artwork.record ||
        objc_getAssociatedObject(cell, &P18ShareCellArtworkKey) != artwork) {
        return;
    }
    P18ShareImageRecord *record = artwork.record;
    __weak UIShareGroupActivityCell *weakCell = cell;
    __weak P18ShareCellArtwork *weakArtwork = artwork;
    BOOL ready = NO;
    UIImage *output = P18ConsumerDestinationIcon(record.image, record.identifier, record.graphic,
        record.table, ^{
            P18ApplyShareCellArtwork(weakCell, weakArtwork, NO);
        }, &ready);
    if (ready || newImage) {
        ((void (*)(id, SEL, UIImage *))P18ShareSetCellImageImplementation)(
            cell, @selector(setImage:), output);
    }
}

static void P18ApplyShareImageViewArtwork(UIView *cell, P18ShareImageViewArtwork *artwork,
                                         BOOL sourceChanged) {
    if (!cell.window || !artwork ||
        objc_getAssociatedObject(cell, &P18ShareCellArtworkKey) != artwork) {
        return;
    }

    UIImageView *imageView = artwork.imageView;
    UIImage *current = imageView.image;
    P18ShareImageRecord *record = artwork.record;
    if (!current ||
        (current != artwork.displayedImage && P18ShareRecordForImage(current) != record)) {
        return;
    }

    __weak UIView *weakCell = cell;
    __weak P18ShareImageViewArtwork *weakArtwork = artwork;
    BOOL ready = NO;
    UIImage *output = P18ConsumerDestinationIcon(record.image, record.identifier, record.graphic,
        record.table, ^{ P18ApplyShareImageViewArtwork(weakCell, weakArtwork, NO); }, &ready);
    if (ready || (sourceChanged && !record.graphic)) {
        artwork.displayedImage = output;
        if (imageView.image.CGImage != output.CGImage) {
            imageView.image = output;
        }
    }
}

static NSHashTable<UIActivityContentViewController *> *P18ShareContentControllers(void) {
    static NSHashTable<UIActivityContentViewController *> *controllers;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ controllers = [NSHashTable weakObjectsHashTable]; });
    return controllers;
}

static void P18ReloadVisibleShareContent(void) {
    P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
    for (UIActivityContentViewController *controller in P18ShareContentControllers().allObjects) {
        if (controller.viewIfLoaded.window) {
            objc_setAssociatedObject(controller, &P18ShareContentAppearanceKey, appearance,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [controller reloadContent];
        }
    }
}

static void P18ScheduleShareReload(void) {
    // Both the icon renderer and the appearance observer deliver on main.
    static BOOL pending;
    if (pending) {
        return;
    }
    pending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        pending = NO;
        P18ReloadVisibleShareContent();
    });
}

static void P18ObserveShareAppearanceOnce(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        __block BOOL usesIOS18IconAssets = P18IOS18IconAssetsAreActive();
        P18ObservePublishedAppearance(^{
            BOOL usesAssets = P18IOS18IconAssetsAreActive();
            BOOL sourceChanged = usesAssets != usesIOS18IconAssets;
            usesIOS18IconAssets = usesAssets;
            for (UIShareGroupActivityCell *cell in P18ShareCells().allObjects) {
                if (cell.window) {
                    P18ShareCellArtwork *artwork =
                        objc_getAssociatedObject(cell, &P18ShareCellArtworkKey);
                    P18ApplyShareCellArtwork(cell, artwork, sourceChanged && !artwork.record.graphic);
                }
            }
            for (UIView *cell in P18ShareImageViewCells().allObjects) {
                P18ApplyShareImageViewArtwork(
                    cell, objc_getAssociatedObject(cell, &P18ShareCellArtworkKey), sourceChanged);
            }
            if (P18HasHostedShareProvider)
                P18ScheduleShareReload();
        });
    });
}

static void P18ClearShareImageViewArtwork(UIView *cell) {
    objc_setAssociatedObject(cell, &P18ShareCellArtworkKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [P18ShareImageViewCells() removeObject:cell];
}

static void P18UpdateShareImageViewArtwork(UIView *cell, UIImageView *imageView, BOOL table) {
    if (!cell.window) {
        return;
    }

    UIImage *current = imageView.image;
    P18ShareImageViewArtwork *artwork = objc_getAssociatedObject(cell, &P18ShareCellArtworkKey);
    if (artwork.imageView == imageView && current && current == artwork.displayedImage) {
        return;
    }

    // Remote destinations use a separate slot and have no tagged image in this view.
    P18ShareImageRecord *record = P18ShareRecordForImage(current);
    if (!record || record.table != table) {
        P18ClearShareImageViewArtwork(cell);
        return;
    }
    if (record != artwork.record || artwork.imageView != imageView) {
        artwork = [P18ShareImageViewArtwork new];
        artwork.record = record;
        artwork.imageView = imageView;
        objc_setAssociatedObject(cell, &P18ShareCellArtworkKey, artwork,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [P18ShareImageViewCells() addObject:cell];
        P18ObserveShareAppearanceOnce();
    }
    P18ApplyShareImageViewArtwork(cell, artwork, NO);
}

static UIImage *P18ApplyShareExtensionArtwork(UIApplicationExtensionActivity *activity,
                                              UIImage *source, BOOL table) {
    if ([[activity class] activityCategory] == UIActivityCategoryShare) {
        return P18ShareExtensionIcon(source, activity.containingAppBundleIdentifier, table);
    }
    return source;
}

%group P18UIKitShareIcons
%hook UIActivity

+ (UIImage *)_activityImageForApplicationBundleIdentifier:(NSString *)bundleIdentifier {
    UIImage *nativeImage = %orig;
    P18TagShareImage(nativeImage, bundleIdentifier, NO, NO);
    return nativeImage;
}

+ (UIImage *)_activitySettingsImageForApplicationBundleIdentifier:(NSString *)bundleIdentifier {
    UIImage *nativeImage = %orig;
    P18TagShareImage(nativeImage, bundleIdentifier, NO, YES);
    return nativeImage;
}

%end
%end

%group P18UIKitShareGraphicIcons
%hook UIAirDropActivity
- (UIImage *)_activityImage {
    UIImage *nativeImage = %orig;
    P18TagShareImage(nativeImage, @"com.apple.graphic-icon.airdrop", YES, NO);
    return nativeImage;
}

- (UIImage *)_activitySettingsImage {
    UIImage *nativeImage = %orig;
    P18TagShareImage(nativeImage, @"com.apple.graphic-icon.airdrop", YES, YES);
    return nativeImage;
}
%end
%end

%group P18ShareExtensionIcons
%hook UIApplicationExtensionActivity

- (UIImage *)_activityImage {
    UIImage *source = %orig;
    return P18ApplyShareExtensionArtwork(self, source, NO);
}

- (UIImage *)_activitySettingsImage {
    UIImage *source = %orig;
    return P18ApplyShareExtensionArtwork(self, source, YES);
}

%end
%end

%group P18ShareRecipientBadges
%hook _UIActivityHelper

+ (UIImage *)transportImageForBundleIdentifier:(NSString *)identifier {
    UIImage *source = %orig;
    return P18ShareRecipientBadge(source, identifier);
}

%end
%end

%group P18LegacyShareRecipientBadges
%hook SDShareSheetSlotManager

- (BOOL)_loadAirDropProxy:(id)proxy
           forAirDropNode:(id)node
               hostLocale:(id)locale
                textColor:(id)color
        sessionConnection:(id)connection {
    BOOL previous = P18LoadingLegacyRecipientBadge;
    P18LoadingLegacyRecipientBadge = YES;
    @try {
        return %orig;
    } @finally {
        P18LoadingLegacyRecipientBadge = previous;
    }
}

%end

%hook UIImage

+ (UIImage *)_applicationIconImageForBundleIdentifier:(NSString *)identifier
                                               format:(int)format
                                                scale:(CGFloat)scale {
    UIImage *source = %orig;
    // On iOS 15 the slot manager requests the transport badge in UIKit format 5.
    return P18LoadingLegacyRecipientBadge && format == 5
               ? P18ShareRecipientBadge(source, identifier)
               : source;
}

%end
%end

%group P18NearbyAirDropBadge
%hook SDShareSheetSlotManager

- (void)createAirDropProxyForNode:(id)node session:(id)session {
    BOOL previous = P18LoadingNearbyAirDropBadge;
    P18LoadingNearbyAirDropBadge = YES;
    @try {
        %orig;
    } @finally {
        P18LoadingNearbyAirDropBadge = previous;
    }
}

%end

%hook UIImage

- (UIImage *)_applicationIconImageForFormat:(int)format precomposed:(BOOL)precomposed {
    UIImage *source = %orig;
    if (!P18LoadingNearbyAirDropBadge || format != 5 || precomposed)
        return source;
    // Nearby devices use a bundled badge instead of a transport app's icon.
    P18LoadingNearbyAirDropBadge = NO;
    return P18ShareRecipientBadge(source, @"com.apple.airdrop");
}

%end
%end

%group P18UIKitShareGroupCells
%hook UIShareGroupActivityCell

- (void)setImage:(UIImage *)image {
    if (!NSThread.isMainThread) {
        %orig;
        return;
    }
    P18ShareImageRecord *record = P18ShareRecordForImage(image);
    if (!record) {
        objc_setAssociatedObject(self, &P18ShareCellArtworkKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [P18ShareCells() removeObject:(UIShareGroupActivityCell *)self];
        %orig;
        return;
    }

    P18ShareCellArtwork *artwork = [P18ShareCellArtwork new];
    artwork.record = record;
    objc_setAssociatedObject(self, &P18ShareCellArtworkKey, artwork,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    UIShareGroupActivityCell *cell = (UIShareGroupActivityCell *)self;
    [P18ShareCells() addObject:cell];
    P18ObserveShareAppearanceOnce();
    P18ApplyShareCellArtwork(cell, artwork, YES);
}

%end
%end

%group P18UIKitLegacyShareGroupCells
%hook UIShareGroupActivityCell

- (void)layoutSubviews {
    %orig;
    UIShareGroupActivityCell *cell = (UIShareGroupActivityCell *)self;
    P18UpdateShareImageViewArtwork(cell, cell.activityImageView, NO);
}

- (void)prepareForReuse {
    %orig;
    P18ClearShareImageViewArtwork(self);
}

%end
%end

%group P18UIKitShareTableCells
%hook _UIActivityUserDefaultsActivityCell

- (void)layoutSubviews {
    %orig;
    _UIActivityUserDefaultsActivityCell *cell = (_UIActivityUserDefaultsActivityCell *)self;
    P18UpdateShareImageViewArtwork(cell, cell.activityImageView, YES);
}

- (void)prepareForReuse {
    %orig;
    P18ClearShareImageViewArtwork(self);
}

%end
%end

%group P18ShareContentLifecycle
%hook UIActivityContentViewController

- (void)viewDidLoad {
    %orig;
    objc_setAssociatedObject(self, &P18ShareContentAppearanceKey, P18ReadPublishedAppearance(),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [P18ShareContentControllers() addObject:self];
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    [P18ShareContentControllers() addObject:self];
    P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
    if (P18HasHostedShareProvider &&
        objc_getAssociatedObject(self, &P18ShareContentAppearanceKey) != appearance) {
        objc_setAssociatedObject(self, &P18ShareContentAppearanceKey, appearance,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self reloadContent];
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    [P18ShareContentControllers() removeObject:self];
}

%end
%end

%group P18HostedShareIcons
%hook SFUIActivityImageProvider

- (void)_handleIconImage:(id)image
        bundleIdentifier:(NSString *)bundleIdentifier
        activityCategory:(NSInteger)category
      contentSizeCategory:(id)contentSizeCategory
             placeholder:(BOOL)placeholder {
    // SharingUI can also supply IconFoundation symbol objects here.
    if (placeholder || ![image isKindOfClass:UIImage.class] ||
        ![bundleIdentifier isKindOfClass:NSString.class] || !bundleIdentifier.length) {
        %orig;
        return;
    }
    P18PublishedAppearance *appearance = P18ReadPublishedAppearance();
    if (!appearance ||
        appearance.style == P18IconImageStyleLight ||
        (appearance.style == P18IconImageStyleTinted && !appearance.tint)) {
        %orig;
        return;
    }

    BOOL ready = NO;
    dispatch_block_t reload = ^{ P18ScheduleShareReload(); };
    UIImage *output = category == UIActivityCategoryShare
        ? P18ConsumerDestinationIcon(image, bundleIdentifier, NO, NO, reload, &ready)
        : P18ConsumerIcon(image, bundleIdentifier, reload, &ready);
    if (!ready) {
        output = image;
    }
    %orig(output, bundleIdentifier, category, contentSizeCategory, placeholder);
}

%end
%end

static BOOL P18ShareMethodMatches(Class cls, SEL selector, const char *encoding) {
    Method method = class_getInstanceMethod(cls, selector);
    return method && strcmp(method_getTypeEncoding(method), encoding) == 0;
}

void P18InstallShareIconHook(void) {
    Class activity = objc_getClass("UIActivity");
    Method appImage = class_getClassMethod(activity,
        @selector(_activityImageForApplicationBundleIdentifier:));
    Method settingsImage = class_getClassMethod(activity,
        @selector(_activitySettingsImageForApplicationBundleIdentifier:));
    if (appImage && settingsImage &&
        strcmp(method_getTypeEncoding(appImage), "@24@0:8@16") == 0 &&
        strcmp(method_getTypeEncoding(settingsImage), "@24@0:8@16") == 0) {
        %init(P18UIKitShareIcons, UIActivity = activity);
    }

    Class airDrop = objc_getClass("UIAirDropActivity");
    if (P18ShareMethodMatches(airDrop, @selector(_activityImage), "@16@0:8") &&
        P18ShareMethodMatches(airDrop, @selector(_activitySettingsImage), "@16@0:8")) {
        %init(P18UIKitShareGraphicIcons, UIAirDropActivity = airDrop);
    }

    Class groupCell = objc_getClass("UIShareGroupActivityCell");
    SEL setImage = @selector(setImage:);
    if (P18ShareMethodMatches(groupCell, setImage, "v24@0:8@16")) {
        P18ShareSetCellImageImplementation = class_getMethodImplementation(groupCell, setImage);
        %init(P18UIKitShareGroupCells, UIShareGroupActivityCell = groupCell);
    } else if (P18ShareMethodMatches(groupCell, @selector(activityImageView), "@16@0:8") &&
               P18ShareMethodMatches(groupCell, @selector(layoutSubviews), "v16@0:8") &&
               P18ShareMethodMatches(groupCell, @selector(prepareForReuse), "v16@0:8")) {
        // iOS 15 assigns local artwork to the image view without a cell-level setter.
        %init(P18UIKitLegacyShareGroupCells, UIShareGroupActivityCell = groupCell);
    }

    Class tableCell = objc_getClass("_UIActivityUserDefaultsActivityCell");
    if (P18ShareMethodMatches(tableCell, @selector(activityImageView), "@16@0:8") &&
        P18ShareMethodMatches(tableCell, @selector(layoutSubviews), "v16@0:8") &&
        P18ShareMethodMatches(tableCell, @selector(prepareForReuse), "v16@0:8")) {
        %init(P18UIKitShareTableCells, _UIActivityUserDefaultsActivityCell = tableCell);
    }

    Class content = objc_getClass("UIActivityContentViewController");
    Method load = class_getInstanceMethod(content, @selector(viewDidLoad));
    Method appear = class_getInstanceMethod(content, @selector(viewDidAppear:));
    Method disappear = class_getInstanceMethod(content, @selector(viewDidDisappear:));
    Method reload = class_getInstanceMethod(content, @selector(reloadContent));
    if (load && appear && disappear && reload &&
        strcmp(method_getTypeEncoding(load), "v16@0:8") == 0 &&
        strcmp(method_getTypeEncoding(appear), "v20@0:8B16") == 0 &&
        strcmp(method_getTypeEncoding(disappear), "v20@0:8B16") == 0 &&
        strcmp(method_getTypeEncoding(reload), "v16@0:8") == 0) {
        %init(P18ShareContentLifecycle, UIActivityContentViewController = content);
    }

}

void P18InstallHostedShareIconHook(void) {
    Class provider = objc_getClass("SFUIActivityImageProvider");
    SEL selector = @selector(_handleIconImage:bundleIdentifier:activityCategory:contentSizeCategory:placeholder:);
    if (!P18ShareMethodMatches(provider, selector, "v52@0:8@16@24q32@40B48")) {
        return;
    }
    %init(P18HostedShareIcons, SFUIActivityImageProvider = provider);
    P18HasHostedShareProvider = YES;
    P18ObserveShareAppearanceOnce();
}

void P18InstallShareExtensionIconHook(void) {
    Class helper = objc_getClass("_UIActivityHelper");
    Class manager = objc_getClass("SDShareSheetSlotManager");
    if (P18ShareMethodMatches(object_getClass(helper), @selector(transportImageForBundleIdentifier:),
                              "@24@0:8@16")) {
        %init(P18ShareRecipientBadges, _UIActivityHelper = helper);
    } else {
        SEL load = @selector(_loadAirDropProxy:forAirDropNode:hostLocale:textColor:sessionConnection:);
        SEL image = @selector(_applicationIconImageForBundleIdentifier:format:scale:);
        if (P18ShareMethodMatches(manager, load, "B56@0:8@16@24@32@40@48") &&
            P18ShareMethodMatches(object_getClass(UIImage.class), image, "@36@0:8@16i24d28")) {
            %init(P18LegacyShareRecipientBadges, SDShareSheetSlotManager = manager);
        }
    }
    SEL createAirDropProxy = @selector(createAirDropProxyForNode:session:);
    SEL composeBadge = @selector(_applicationIconImageForFormat:precomposed:);
    if (P18ShareMethodMatches(manager, createAirDropProxy, "v32@0:8@16@24") &&
        P18ShareMethodMatches(UIImage.class, composeBadge, "@24@0:8i16B20")) {
        %init(P18NearbyAirDropBadge, SDShareSheetSlotManager = manager);
    }

    Class activity = objc_getClass("UIApplicationExtensionActivity");
    if (P18ShareMethodMatches(object_getClass(activity), @selector(activityCategory), "q16@0:8") &&
        P18ShareMethodMatches(activity, @selector(containingAppBundleIdentifier), "@16@0:8") &&
        P18ShareMethodMatches(activity, @selector(_activityImage), "@16@0:8") &&
        P18ShareMethodMatches(activity, @selector(_activitySettingsImage), "@16@0:8")) {
        %init(P18ShareExtensionIcons, UIApplicationExtensionActivity = activity);
        __block P18PublishedAppearance *previous = P18ReadPublishedAppearance();
        P18ObservePublishedAppearance(^{
            P18PublishedAppearance *current = P18ReadPublishedAppearance();
            if (!current) return;
            BOOL sourceChanged = previous &&
                P18AppearanceUsesIOS18IconAssets(previous.state) !=
                    P18AppearanceUsesIOS18IconAssets(current.state);
            previous = current;
            if (sourceChanged) {
                // SpringBoard's respring leaves sharingd and its published image slots alive.
                kill(getpid(), SIGTERM);
            }
        });
    }
}
