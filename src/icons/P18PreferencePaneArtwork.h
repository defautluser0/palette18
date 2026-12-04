#import "P18IconRenderer.h"

NS_ASSUME_NONNULL_BEGIN

/// Returns the 29 pt Preferences row icon, or nil when the appearance needs a
/// tint color but none was supplied.
FOUNDATION_EXPORT UIImage *_Nullable P18PreferencePaneSettingsRowIcon(P18IconImageStyle style,
                                                                      UIColor *_Nullable tint,
                                                                      CGFloat scale);

/// Returns the 80 pt preferences header artwork at the requested appearance.
FOUNDATION_EXPORT UIImage *_Nullable P18PreferencePaneHeaderIcon(P18IconImageStyle style,
                                                                 UIColor *_Nullable tint,
                                                                 CGFloat scale);

NS_ASSUME_NONNULL_END
