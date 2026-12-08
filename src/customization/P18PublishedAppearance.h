#import "../icons/P18IconRenderer.h"

NS_ASSUME_NONNULL_BEGIN

@interface P18PublishedAppearance : NSObject
@property (nonatomic, readonly) uint64_t state;
@property (nonatomic, readonly) P18IconImageStyle style;
@property (nonatomic, strong, readonly, nullable) UIColor *tint;
@end

FOUNDATION_EXPORT BOOL P18PublishAppearance(P18IconImageStyle style, UIColor *_Nullable tint);
FOUNDATION_EXPORT P18PublishedAppearance *_Nullable P18ReadPublishedAppearance(void);
FOUNDATION_EXPORT BOOL P18IOS18IconAssetsAreActive(void);
FOUNDATION_EXPORT BOOL P18ObservePublishedAppearance(dispatch_block_t handler);

NS_ASSUME_NONNULL_END
