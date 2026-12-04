#import <UIKit/UIKit.h>

#import "../customization/P18PublishedAppearance.h"

NS_ASSUME_NONNULL_BEGIN

/// Schedules one Settings-row rendition on the verified-artwork or generic
/// fallback lane. Completion runs on the main queue; its image is nil if the
/// rendition could not be produced or the requested appearance became stale.
/// The returned operation is already enqueued and may be cancelled by its owner.
FOUNDATION_EXPORT NSOperation *
P18PrepareSettingsRowIcon(UIImage *source, NSString *identifier, UITraitCollection *traits,
                          P18PublishedAppearance *appearance, BOOL hasTableArtwork,
                          void (^completion)(UIImage *_Nullable image));

NS_ASSUME_NONNULL_END
