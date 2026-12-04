#import <Foundation/Foundation.h>

@class PSSpecifier;

NS_ASSUME_NONNULL_BEGIN

/// PreferenceLoader supplies its own row artwork outside LaunchServices.
FOUNDATION_EXPORT NSString *const P18PreferenceIconPrefix;
FOUNDATION_EXPORT NSString *const P18OwnSettingsRowIdentifier;
/// Whether the optional Palette18 appearance should be applied to this row.
BOOL P18SettingsIconStylingEnabledForIdentifier(NSString *identifier);
NSString *_Nullable P18SettingsPreferenceIconIdentifier(PSSpecifier *specifier);

/// Returns the verified iOS 18 IconServices identifier for a built-in Settings row.
/// Graphic identifiers use the `com.apple.graphic-icon.*` namespace; app identifiers
/// are bundle identifiers. Rows without a verified mapping return nil.
NSString *_Nullable P18SettingsIconIdentifierForSpecifier(PSSpecifier *specifier);

NS_ASSUME_NONNULL_END
