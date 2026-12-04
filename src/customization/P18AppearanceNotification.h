#import "../icons/P18IconRenderer.h"

NS_ASSUME_NONNULL_BEGIN

/// The Preferences bundle and the tweak share this Darwin notification and its wire format.
FOUNDATION_EXPORT const char P18AppearanceNotificationName[];
FOUNDATION_EXPORT BOOL P18ReadCurrentIconStyle(P18IconImageStyle *style,
                                               UIColor *_Nullable *_Nullable tint);

int P18AppearanceStateToken(void);
uint64_t P18EncodeAppearance(P18IconImageStyle style, UIColor *_Nullable tint, BOOL *valid);
BOOL P18DecodeAppearance(uint64_t state, P18IconImageStyle *style,
                         UIColor *_Nullable *_Nullable tint);

NS_ASSUME_NONNULL_END
