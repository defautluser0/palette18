#import "../src/customization/P18WallpaperProfile.h"
#import "../src/springboard/P18WallpaperDimming.h"

#import <Foundation/Foundation.h>

@interface PBUIWallpaperConfiguration : NSObject
@property (nonatomic, copy) NSData *wallpaperImageHashData;
@end

@implementation PBUIWallpaperConfiguration
@end

@interface PBUIWallpaperConfigurationManager : NSObject
@property (nonatomic, strong) PBUIWallpaperConfiguration *homeScreenWallpaperConfiguration;
@end

@implementation PBUIWallpaperConfigurationManager
@end

@interface PRSPosterConfiguration : NSObject
@property (nonatomic, copy) NSUUID *serverUUID;
@end

@implementation PRSPosterConfiguration
@end

@interface PBUIWallpaperViewController : NSObject
@end

@implementation PBUIWallpaperViewController
@end

@interface PBUIWallpaperRemoteViewController : NSObject
@end

@implementation PBUIWallpaperRemoteViewController
@end

@interface SBWallpaperController : NSObject {
  @public
    PRSPosterConfiguration *_activeHomeScreenPosterConfiguration;
    PRSPosterConfiguration *_activeLockScreenPosterConfiguration;
    id _rootWallpaperViewController;
}
@property (nonatomic, strong) PBUIWallpaperConfigurationManager *wallpaperConfigurationManager;
+ (instancetype)sharedInstance;
@end

static SBWallpaperController *P18TestSharedWallpaperController;

@implementation SBWallpaperController
+ (instancetype)sharedInstance {
    return P18TestSharedWallpaperController;
}
@end

static void P18AssertProfile(NSUserDefaults *defaults, NSString *identifier, NSDictionary *profiles,
                             NSInteger expectedStyle) {
    NSDictionary *profile = profiles[identifier];
    NSCAssert([profile[@"Style"] isEqual:@(expectedStyle)],
              @"Wallpaper %@ must select the expected saved profile", identifier);
    NSCAssert([P18WallpaperProfileIdentifier(defaults, identifier) isEqualToString:identifier],
              @"A resolved native wallpaper must select its own profile");
    NSCAssert([[defaults stringForKey:@"LastActiveWallpaper"] isEqualToString:identifier],
              @"A resolved native wallpaper must update the remembered profile");
}

int main(void) {
    @autoreleasepool {
        NSString *suiteName = [NSString
            stringWithFormat:@"moe.sayaome.palette18.wallpaper-tests.%@", NSUUID.UUID.UUIDString];
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:suiteName];
        [defaults removePersistentDomainForName:suiteName];

        NSUUID *previousUUID = NSUUID.UUID;
        NSUUID *activeUUID = NSUUID.UUID;
        NSString *previousIdentifier = [@"poster/" stringByAppendingString:previousUUID.UUIDString];
        NSString *activeIdentifier = [@"poster/" stringByAppendingString:activeUUID.UUIDString];
        NSDictionary *profiles = @{
            @"legacy": @{
                @"Style": @3,
                @"Tint": @{
                    @"Hue": @0.23,
                    @"HueVariation": @(-0.540483730114478),
                    @"Saturation": @0.94,
                    @"Luminance": @0.51,
                },
            },
            previousIdentifier: @{@"Style": @1},
            activeIdentifier: @{@"Style": @0},
        };

        P18TestSharedWallpaperController = [SBWallpaperController new];
        PBUIWallpaperConfigurationManager *manager = [PBUIWallpaperConfigurationManager new];
        manager.homeScreenWallpaperConfiguration = [PBUIWallpaperConfiguration new];
        P18TestSharedWallpaperController.wallpaperConfigurationManager = manager;

        PBUIWallpaperConfiguration *staleConfiguration = [PBUIWallpaperConfiguration new];
        staleConfiguration.wallpaperImageHashData =
            [@"stale-wallpaper-hash" dataUsingEncoding:NSUTF8StringEncoding];
        manager.homeScreenWallpaperConfiguration = staleConfiguration;

        NSCAssert(P18CurrentWallpaperIdentifier() == nil,
                  @"A modern presenter without a poster UUID must ignore a stale image hash");
        NSCAssert(
            P18WallpaperProfileIdentifier(defaults, nil) == nil,
            @"A new installation without an active or remembered profile must stay unresolved");
        NSCAssert([P18WallpaperProfileIdentifier(defaults, @"legacy") isEqualToString:@"legacy"],
                  @"A genuine legacy identifier must select the retained legacy profile");

        [defaults setObject:previousIdentifier forKey:@"LastActiveWallpaper"];
        NSCAssert(P18CurrentWallpaperIdentifier() == nil,
                  @"An absent poster UUID during startup must remain unresolved");
        NSCAssert([P18WallpaperProfileIdentifier(defaults, nil) isEqualToString:previousIdentifier],
                  @"An unresolved startup must retain the last active wallpaper profile");
        P18AssertProfile(defaults, previousIdentifier, profiles, 1);

        PRSPosterConfiguration *poster = [PRSPosterConfiguration new];
        P18TestSharedWallpaperController->_activeHomeScreenPosterConfiguration = poster;
        poster.serverUUID = activeUUID;
        NSString *resolvedIdentifier = P18CurrentWallpaperIdentifier();
        NSCAssert([resolvedIdentifier isEqualToString:activeIdentifier],
                  @"A loaded poster UUID must select its own wallpaper profile");
        P18AssertProfile(defaults, resolvedIdentifier, profiles, 0);

        P18TestSharedWallpaperController->_activeHomeScreenPosterConfiguration = nil;
        NSCAssert(P18CurrentWallpaperIdentifier() == nil,
                  @"A transient poster gap must ignore the cached wallpaper hash");
        NSCAssert(
            [P18WallpaperProfileIdentifier(defaults, nil) isEqualToString:activeIdentifier],
            @"A transient identity gap must retain the profile last resolved by the native API");
        NSString *restored =
            P18WallpaperProfileIdentifier(defaults, P18CurrentWallpaperIdentifier());
        NSCAssert([profiles[restored][@"Style"] isEqual:@0] &&
                      [profiles[@"legacy"][@"Style"] isEqual:@3],
                  @"Startup must select the remembered Automatic profile with the green legacy "
                  @"record intact");

        PBUIWallpaperConfiguration *imageConfiguration = [PBUIWallpaperConfiguration new];
        imageConfiguration.wallpaperImageHashData =
            [@"wallpaper-image" dataUsingEncoding:NSUTF8StringEncoding];
        manager.homeScreenWallpaperConfiguration = imageConfiguration;
        P18TestSharedWallpaperController->_rootWallpaperViewController =
            [PBUIWallpaperViewController new];
        NSString *imageIdentifier = P18CurrentWallpaperIdentifier();
        NSCAssert([imageIdentifier hasPrefix:@"image/"],
                  @"A native legacy wallpaper image hash must remain a stable identity");
        NSCAssert([P18WallpaperProfileIdentifier(defaults, imageIdentifier)
                      isEqualToString:imageIdentifier],
                  @"A resolved native image hash must take precedence over a remembered profile");

        imageConfiguration.wallpaperImageHashData = nil;
        manager.homeScreenWallpaperConfiguration = nil;
        NSCAssert(
            P18CurrentWallpaperIdentifier() == nil,
            @"A legacy presenter before wallpaper configuration is ready must stay unresolved");
        manager.homeScreenWallpaperConfiguration = [PBUIWallpaperConfiguration new];
        NSCAssert(
            [P18CurrentWallpaperIdentifier() isEqualToString:@"legacy"],
            @"A ready legacy presenter without an image hash must retain its legacy identity");
        NSCAssert([P18WallpaperProfileIdentifier(defaults, @"legacy") isEqualToString:@"legacy"],
                  @"A genuine legacy wallpaper must restore its own saved profile");

        P18TestSharedWallpaperController->_rootWallpaperViewController =
            [PBUIWallpaperRemoteViewController new];
        NSCAssert([P18CurrentWallpaperIdentifier() isEqualToString:@"legacy"],
                  @"The native remote legacy presenter must also be recognized");

        [defaults removePersistentDomainForName:suiteName];
        P18TestSharedWallpaperController = nil;
        puts("Wallpaper startup and profile resolution passed.");
    }
    return 0;
}
