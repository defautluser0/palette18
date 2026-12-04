#import <Foundation/Foundation.h>

@class PSSpecifier;

NS_ASSUME_NONNULL_BEGIN

/// Returns the native icon identifier for a row from PrivacySettingsUI's
/// verified Privacy.plist, or nil when the row has no static artwork.
FOUNDATION_EXPORT NSString *_Nullable P18SettingsPrivacyIconIdentifierForSpecifier(
    PSSpecifier *specifier);

NS_ASSUME_NONNULL_END
