#import <UIKit/UIKit.h>

@class PSSpecifier, PSTableCell;

NS_ASSUME_NONNULL_BEGIN

/// Owns the artwork state attached to Preferences table cells.
@interface P18SettingsArtwork : NSObject
+ (void)configureAppIDProperty:(NSString *)property nativeSetterImplementation:(IMP)implementation;
+ (UITraitCollection *_Nullable)requestTraitsForCell:(PSTableCell *)cell;
+ (void)refreshCell:(PSTableCell *)cell
              withSpecifier:(PSSpecifier *)specifier
    performingNativeRefresh:(dispatch_block_t)nativeRefresh;
+ (UIImage *_Nullable)prepareLazyIcon:(UIImage *_Nullable)icon
                           identifier:(NSString *)identifier
                               traits:(UITraitCollection *_Nullable)traits;
+ (void)didMoveToWindow:(PSTableCell *)cell;
+ (void)prepareForReuse:(PSTableCell *)cell;
+ (id<UIContentConfiguration>)contentConfiguration:(id<UIContentConfiguration>)configuration
                                              cell:(PSTableCell *)cell;
+ (void)installObservers;
@end

NS_ASSUME_NONNULL_END
