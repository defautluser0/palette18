#import <UIKit/UIKit.h>
#import "../customization/P18PublishedAppearance.h"

NS_ASSUME_NONNULL_BEGIN

typedef void (^P18ConsumerIconReadyHandler)(void);

UIImage *_Nullable P18ConsumerIcon(UIImage *_Nullable source, NSString *_Nullable bundleIdentifier,
                                   P18ConsumerIconReadyHandler _Nullable completion,
                                   BOOL *_Nullable ready);
UIImage *_Nullable P18PrepareSettingsIcon(UIImage *source, NSString *identifier,
                                          UITraitCollection *traits,
                                          P18PublishedAppearance *appearance);
UIImage *P18ConsumerDestinationIcon(UIImage *source, NSString *identifier, BOOL graphic, BOOL table,
                                    P18ConsumerIconReadyHandler _Nullable completion,
                                    BOOL *_Nullable ready);
UIImage *_Nullable P18ShareExtensionIcon(UIImage *_Nullable source,
                                         NSString *_Nullable containingBundleIdentifier,
                                         BOOL table);
UIImage *_Nullable P18ShareRecipientBadge(UIImage *_Nullable source,
                                          NSString *_Nullable transportBundleIdentifier);

void P18InstallSettingsIconHook(void);
void P18InstallShareIconHook(void);
void P18InstallShareExtensionIconHook(void);
void P18InstallHostedShareIconHook(void);

NS_ASSUME_NONNULL_END
