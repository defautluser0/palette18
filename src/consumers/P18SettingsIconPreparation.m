#import "P18SettingsIconPreparation.h"

#import "P18ConsumerIcons.h"
#import "P18SettingsDiskCache.h"
#import "P18SettingsIconSources.h"
#import "../icons/P18SystemIconAssets.h"

static BOOL P18SettingsAppearanceIsCurrent(P18PublishedAppearance *appearance) {
    P18PublishedAppearance *current = P18ReadPublishedAppearance();
    return current && current.state == appearance.state;
}

static NSOperationQueue *P18SettingsPreparationQueue(BOOL verifiedArtwork) {
    static NSOperationQueue *tableQueue;
    static NSOperationQueue *fallbackQueue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        tableQueue = [NSOperationQueue new];
        tableQueue.name = @"moe.sayaome.palette18.settings-table-artwork";
        tableQueue.maxConcurrentOperationCount = 1;
        tableQueue.qualityOfService = NSQualityOfServiceUserInitiated;

        fallbackQueue = [NSOperationQueue new];
        fallbackQueue.name = @"moe.sayaome.palette18.settings-generic-artwork";
        fallbackQueue.maxConcurrentOperationCount = 1;
        fallbackQueue.qualityOfService = NSQualityOfServiceUserInitiated;
    });
    return verifiedArtwork ? tableQueue : fallbackQueue;
}

NSOperation *P18PrepareSettingsRowIcon(UIImage *source, NSString *identifier,
                                       UITraitCollection *traits,
                                       P18PublishedAppearance *appearance, BOOL hasTableArtwork,
                                       void (^completion)(UIImage *_Nullable image)) {
    NSBlockOperation *operation = [NSBlockOperation new];
    __weak NSOperation *weakOperation = operation;
    [operation addExecutionBlock:^{
        @autoreleasepool {
            UIImage *image = nil;
            if (P18SettingsAppearanceIsCurrent(appearance) &&
                P18SettingsIconStylingEnabledForIdentifier(identifier)) {
                if (hasTableArtwork) {
                    image = [P18SystemIconAssets
                        presentationIconForIdentifier:identifier
                                              surface:P18DestinationSettingsTable
                                       referenceImage:source
                                                style:appearance.style
                                            tintColor:appearance.tint];
                }
                if (!image && !weakOperation.cancelled)
                    image = P18PrepareSettingsIcon(source, identifier, traits, appearance);
            }
            // A completed rendition belongs to the provider even if the row
            // has scrolled off screen while its source was being prepared.
            if (image && P18SettingsAppearanceIsCurrent(appearance) &&
                P18SettingsIconStylingEnabledForIdentifier(identifier))
                [P18SettingsDiskCache.sharedCache storeImage:image
                                                 sourceImage:source
                                                  identifier:identifier
                                                  appearance:appearance
                                                      traits:traits];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(!weakOperation.cancelled && P18SettingsAppearanceIsCurrent(appearance) &&
                                   P18SettingsIconStylingEnabledForIdentifier(identifier)
                               ? image
                               : nil);
            });
        }
    }];
    [P18SettingsPreparationQueue(hasTableArtwork) addOperation:operation];
    return operation;
}
