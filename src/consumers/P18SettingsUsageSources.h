#import <Foundation/Foundation.h>

@class PSSpecifier;

NS_ASSUME_NONNULL_BEGIN

/// Resolves application artwork from Battery and Storage's native row models.
FOUNDATION_EXPORT NSString *_Nullable P18SettingsUsageIconIdentifierForSpecifier(
    PSSpecifier *specifier);

NS_ASSUME_NONNULL_END
