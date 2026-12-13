#import <Preferences/PSViewController.h>
#import <UIKit/UIKit.h>
#import <notify.h>

#import "../../src/customization/P18TweakPreferences.h"
#import "../../src/customization/P18AppearanceNotification.h"
#import "../../src/icons/P18PreferencePaneArtwork.h"

typedef NS_OPTIONS(NSUInteger, SBSRelaunchActionOptions) {
    SBSRelaunchActionOptionsFadeToBlackTransition = 1 << 2,
};

@interface SBSRelaunchAction : NSObject
+ (instancetype)actionWithReason:(NSString *)reason
                         options:(SBSRelaunchActionOptions)options
                       targetURL:(nullable NSURL *)targetURL;
@end

@interface FBSSystemService : NSObject
+ (instancetype)sharedService;
- (void)sendActions:(NSSet *)actions withResult:(void (^)(NSError * _Nullable error))result;
@end

@class P18PreferencesPageController;

@interface P18RootListController : PSViewController
@property (nonatomic, strong) P18PreferencesPageController *pageController;
@end

@interface P18PreferencesPageController : UITableViewController
@end

static NSString *const P18ProfileCellIdentifier = @"P18ProfileCell";
static NSString *const P18SourceCellIdentifier = @"P18SourceCell";
static NSString *const P18IOS18IconArtworkTitle = @"Use iOS 18 App Icon Artwork";

typedef struct {
    NSString *name;
    NSString *role;
    NSString *avatarName;
    NSString *urlString;
} P18Contributor;

static const P18Contributor P18Contributors[] = {
    {@"𑣲sayaome", @"Lead Developer", @"sayaome", @"https://sayaome.moe"},
    {@"rllbe", @"iOS 17 & RootHide", @"rllbe", @"https://github.com/sayaome/palette18/pull/1"},
    {@"defautluser0", @"Spanish localization", @"defautluser0",
     @"https://github.com/sayaome/palette18/pull/7"},
};

typedef NS_ENUM(NSInteger, P18SettingsSection) {
    P18SettingsSectionCustomization,
    P18SettingsSectionContributors,
    P18SettingsSectionProject,
    P18SettingsSectionCount
};

static UIColor *P18SettingsBackgroundColor(void) {
    // Use the same color getter as Settings so the backgrounds still match with Flora (or any other theming tweak?) enabled.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return UIColor.groupTableViewBackgroundColor;
#pragma clang diagnostic pop
}

static NSString *P18BuildLabel(NSString *version) {
    if (!version.length) return nil;
    NSRange revision = [version rangeOfString:@"(?<=[+~]git\\.)[0-9a-f]+$"
                                      options:NSRegularExpressionSearch];
    if (revision.location != NSNotFound) {
        return [NSString stringWithFormat:@"Dev build · %@", [version substringWithRange:revision]];
    }
    return [NSString stringWithFormat:@"Version %@", version];
}

@interface P18PreferencesPageController ()
@property (nonatomic, strong) UIImageView *brandImageView;
@property (nonatomic) uint64_t headerAppearance;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *versionLabel;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UISwitch *enabledSwitch;
@property (nonatomic, strong) UISwitch *widgetTintSwitch;
@property (nonatomic, strong) UISwitch *tweakIconStylingSwitch;
@property (nonatomic, strong) UISwitch *ios18IconAssetsSwitch;
@property (nonatomic, strong) UISwitch *automaticWallpaperDimmingSwitch;
@property (nonatomic, strong) UIButton *respringControl;
@property (nonatomic, strong) NSURL *repositoryURL;
@property (nonatomic) int appearanceToken;
@end

@implementation P18RootListController

- (instancetype)init {
    self = [super init];
    if (self) {
        _pageController = [P18PreferencesPageController new];
        self.title = @"Palette18";
    }
    return self;
}

- (instancetype)initForContentSize:(CGSize)contentSize {
    (void)contentSize;
    return [self init];
}

- (UINavigationItem *)navigationItem {
    return self.pageController ? self.pageController.navigationItem : [super navigationItem];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = P18SettingsBackgroundColor();
    P18PreferencesPageController *page = self.pageController;
    [self addChildViewController:page];
    page.view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:page.view];

    [NSLayoutConstraint activateConstraints:@[
        [page.view.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [page.view.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [page.view.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [page.view.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    [page didMoveToParentViewController:self];
}

@end

@implementation P18PreferencesPageController

- (instancetype)init {
    self = [super initWithStyle:UITableViewStyleInsetGrouped];
    if (self) {
        self.title = @"Palette18";
        self.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
        self.appearanceToken = -1;
    }
    return self;
}

- (void)dealloc {
    if (self.appearanceToken >= 0) {
        notify_cancel(self.appearanceToken);
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.tableView.backgroundColor = P18SettingsBackgroundColor();
    self.tableView.accessibilityIdentifier = @"palette18.preferences";
    self.tableView.rowHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedRowHeight = 44.0;
    self.tableView.sectionHeaderHeight = UITableViewAutomaticDimension;
    self.tableView.estimatedSectionHeaderHeight = 24.0;

    UILabel *kaomoji = [UILabel new];
    kaomoji.text = @"(ﾉ◕ヮ◕)ﾉ*:･ﾟ✧";
    kaomoji.textAlignment = NSTextAlignmentCenter;
    kaomoji.textColor = UIColor.tertiaryLabelColor;
    kaomoji.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle3];
    kaomoji.adjustsFontForContentSizeCategory = YES;
    kaomoji.numberOfLines = 0;
    kaomoji.isAccessibilityElement = NO;
    self.tableView.tableFooterView = kaomoji;

    NSString *repository = [NSBundle bundleForClass:self.class]
        .infoDictionary[@"RepositoryURL"];
    NSURL *candidate = [repository isKindOfClass:NSString.class] ?
        [NSURL URLWithString:repository] : nil;
    if ([candidate.scheme.lowercaseString isEqualToString:@"https"] && candidate.host.length) {
        self.repositoryURL = candidate;
    }

    [self buildHeader];
    [self buildSwitches];
    [self buildRespringButton];
    [self updateRespringButtonAnimated:NO];
    [self refreshHeaderArtwork];
    __weak typeof(self) weakSelf = self;
    int token = -1;
    int status = notify_register_dispatch(P18AppearanceNotificationName, &token,
                             dispatch_get_main_queue(), ^(int unused) {
        (void)unused;
        [weakSelf refreshHeaderArtwork];
    });
    if (status == NOTIFY_STATUS_OK) self.appearanceToken = token;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    self.enabledSwitch.on = P18TweakIsEnabled();
    self.widgetTintSwitch.on = P18WidgetTintIsEnabled();
    self.tweakIconStylingSwitch.on = P18TweakIconStylingIsEnabled();
    self.ios18IconAssetsSwitch.on = P18IOS18IconAssetsAreEnabled();
    self.automaticWallpaperDimmingSwitch.on = P18AutomaticWallpaperDimmingIsEnabled();
    self.widgetTintSwitch.enabled = self.enabledSwitch.on;
    self.tweakIconStylingSwitch.enabled = self.enabledSwitch.on;
    self.ios18IconAssetsSwitch.enabled = self.enabledSwitch.on;
    self.automaticWallpaperDimmingSwitch.enabled = self.enabledSwitch.on;
    [self refreshHeaderArtwork];
    [self updateRespringButtonAnimated:animated];
}

- (void)buildHeader {
    UIImageView *brand = [UIImageView new];
    brand.translatesAutoresizingMaskIntoConstraints = NO;
    brand.contentMode = UIViewContentModeScaleAspectFit;
    brand.accessibilityLabel = @"Palette18";
    self.brandImageView = brand;

    UILabel *title = [UILabel new];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = @"Palette18";
    title.textColor = UIColor.labelColor;
    title.textAlignment = NSTextAlignmentCenter;
    title.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleLargeTitle]
        scaledFontForFont:[UIFont systemFontOfSize:34.0 weight:UIFontWeightBold]];
    title.adjustsFontForContentSizeCategory = YES;
    title.numberOfLines = 0;
    self.titleLabel = title;

    UILabel *version = [UILabel new];
    version.translatesAutoresizingMaskIntoConstraints = NO;
    NSBundle *bundle = [NSBundle bundleForClass:self.class];
    NSString *versionFile = [bundle pathForResource:@"PackageVersion" ofType:@"txt"];
    NSString *build = versionFile ?
        [NSString stringWithContentsOfFile:versionFile encoding:NSUTF8StringEncoding error:nil] :
        nil;
    build = [build stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!build.length) build = bundle.infoDictionary[@"CFBundleShortVersionString"];
    version.text = P18BuildLabel(build);
    version.textColor = UIColor.secondaryLabelColor;
    version.textAlignment = NSTextAlignmentCenter;
    version.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
    version.adjustsFontForContentSizeCategory = YES;
    version.numberOfLines = 0;
    self.versionLabel = version;

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[brand, title, version]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 4.0;
    [stack setCustomSpacing:14.0 afterView:brand];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0,
                                                               self.tableView.bounds.size.width,
                                                               200.0)];
    [header addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [brand.widthAnchor constraintEqualToConstant:80.0],
        [brand.heightAnchor constraintEqualToConstant:80.0],
        [stack.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:20.0],
        [stack.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-20.0],
        [stack.topAnchor constraintEqualToAnchor:header.topAnchor constant:24.0],
        [stack.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-16.0],
    ]];
    self.headerView = header;
    self.tableView.tableHeaderView = header;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = self.tableView.bounds.size.width;
    CGSize size = [self.headerView systemLayoutSizeFittingSize:CGSizeMake(width, 0.0)
                                withHorizontalFittingPriority:UILayoutPriorityRequired
                                      verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    if (fabs(self.headerView.frame.size.height - size.height) > 0.5 ||
        fabs(self.headerView.frame.size.width - width) > 0.5) {
        self.headerView.frame = CGRectMake(0.0, 0.0, width, size.height);
        self.tableView.tableHeaderView = self.headerView;
    }
    UIView *footer = self.tableView.tableFooterView;
    CGFloat footerHeight = ceil([footer sizeThatFits:CGSizeMake(width, CGFLOAT_MAX)].height) + 16.0;
    if (fabs(footer.frame.size.height - footerHeight) > 0.5) {
        footer.frame = CGRectMake(0.0, 0.0, width, footerHeight);
        self.tableView.tableFooterView = footer;
    }
}

- (void)buildSwitches {
    self.enabledSwitch = [UISwitch new];
    self.enabledSwitch.accessibilityLabel = @"Enabled";
    [self.enabledSwitch addTarget:self action:@selector(enabledChanged:)
                  forControlEvents:UIControlEventValueChanged];

    self.widgetTintSwitch = [UISwitch new];
    self.widgetTintSwitch.accessibilityLabel = @"Tint Widgets";
    [self.widgetTintSwitch addTarget:self action:@selector(widgetTintChanged:)
                    forControlEvents:UIControlEventValueChanged];

    self.tweakIconStylingSwitch = [UISwitch new];
    self.tweakIconStylingSwitch.accessibilityLabel = @"Style Tweak Icons";
    [self.tweakIconStylingSwitch addTarget:self action:@selector(tweakIconStylingChanged:)
                           forControlEvents:UIControlEventValueChanged];

    self.ios18IconAssetsSwitch = [UISwitch new];
    self.ios18IconAssetsSwitch.accessibilityLabel = P18IOS18IconArtworkTitle;
    [self.ios18IconAssetsSwitch addTarget:self action:@selector(ios18IconAssetsChanged:)
                          forControlEvents:UIControlEventValueChanged];

    self.automaticWallpaperDimmingSwitch = [UISwitch new];
    self.automaticWallpaperDimmingSwitch.accessibilityLabel = @"Auto-Dim Wallpaper";
    [self.automaticWallpaperDimmingSwitch addTarget:self action:@selector(automaticWallpaperDimmingChanged:)
                                   forControlEvents:UIControlEventValueChanged];
}

- (void)enabledChanged:(UISwitch *)sender {
    if (![self persistSetting:P18SetTweakEnabled(sender.on) sender:sender
                     previous:!sender.on label:@"Enabled"]) return;
    self.widgetTintSwitch.enabled = sender.on;
    self.tweakIconStylingSwitch.enabled = sender.on;
    self.ios18IconAssetsSwitch.enabled = sender.on;
    self.automaticWallpaperDimmingSwitch.enabled = sender.on;
    [self refreshHeaderArtwork];
    [self updateRespringButtonAnimated:YES];
}

- (void)widgetTintChanged:(UISwitch *)sender {
    if (![self persistSetting:P18SetWidgetTintEnabled(sender.on) sender:sender
                     previous:!sender.on label:@"Tint Widgets"]) return;
    [self updateRespringButtonAnimated:YES];
}

- (void)tweakIconStylingChanged:(UISwitch *)sender {
    if ([self persistSetting:P18SetTweakIconStylingEnabled(sender.on) sender:sender
                    previous:!sender.on label:@"Style Tweak Icons"]) {
        [self refreshHeaderArtwork];
    }
}

- (void)ios18IconAssetsChanged:(UISwitch *)sender {
    if ([self persistSetting:P18SetIOS18IconAssetsEnabled(sender.on) sender:sender
                     previous:!sender.on label:P18IOS18IconArtworkTitle]) {
        [self updateRespringButtonAnimated:YES];
    }
}

- (void)automaticWallpaperDimmingChanged:(UISwitch *)sender {
    [self persistSetting:P18SetAutomaticWallpaperDimmingEnabled(sender.on) sender:sender
                previous:!sender.on label:@"Auto-Dim Wallpaper"];
}

- (BOOL)persistSetting:(BOOL)saved sender:(UISwitch *)sender previous:(BOOL)previous
                 label:(NSString *)label {
    if (saved) return YES;
    sender.on = previous;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Palette18"
        message:[NSString stringWithFormat:@"%@ could not be saved.", label]
        preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
        style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
    return NO;
}

- (void)buildRespringButton {
    UIButton *control = [UIButton buttonWithType:UIButtonTypeSystem];
    [control setTitle:@"Respring" forState:UIControlStateNormal];
    control.titleLabel.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]
        scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
    control.titleLabel.adjustsFontForContentSizeCategory = YES;
    [control addTarget:self action:@selector(respring) forControlEvents:UIControlEventTouchUpInside];
    control.userInteractionEnabled = NO;
    control.isAccessibilityElement = NO;
    control.alpha = 0.0;
    self.respringControl = control;
    // Preferences can attach a newly inserted bar item after the switch callback.
    // Keep its slot attached so even the first fade starts on the visible control.
    UIStackView *slot = [[UIStackView alloc] initWithArrangedSubviews:@[control]];
    slot.accessibilityElementsHidden = YES;
    slot.userInteractionEnabled = NO;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:slot];
}

- (void)updateRespringButtonAnimated:(BOOL)animated {
    UIButton *control = self.respringControl;
    BOOL required = P18PreferencesRequireRespring();
    if (control.userInteractionEnabled == required) return;
    control.userInteractionEnabled = required;
    control.isAccessibilityElement = required;
    UIView *slot = self.navigationItem.rightBarButtonItem.customView;
    slot.userInteractionEnabled = required;
    slot.accessibilityElementsHidden = !required;
    void (^setOpacity)(void) = ^{ control.alpha = required ? 1.0 : 0.0; };
    if (animated && !UIAccessibilityIsReduceMotionEnabled()) {
        [UIView animateWithDuration:0.28 delay:0
            options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction |
                    UIViewAnimationOptionCurveEaseInOut
            animations:setOpacity completion:nil];
    } else {
        [control.layer removeAnimationForKey:@"opacity"];
        setOpacity();
    }
}

- (void)respring {
    Class actionClass = NSClassFromString(@"SBSRelaunchAction");
    Class serviceClass = NSClassFromString(@"FBSSystemService");
    SEL actionSelector = @selector(actionWithReason:options:targetURL:);
    SEL serviceSelector = @selector(sharedService);
    SEL sendActionsSelector = @selector(sendActions:withResult:);
    if (!actionClass || !serviceClass ||
        ![actionClass respondsToSelector:actionSelector] ||
        ![serviceClass respondsToSelector:serviceSelector] ||
        ![serviceClass instancesRespondToSelector:sendActionsSelector]) {
        [self showRespringError:@"The system respring service is unavailable."];
        return;
    }

    SBSRelaunchAction *action = [actionClass
        actionWithReason:@"Palette18 settings changed"
        options:SBSRelaunchActionOptionsFadeToBlackTransition targetURL:nil];
    FBSSystemService *service = [serviceClass sharedService];
    if (!action || !service) {
        [self showRespringError:@"The system could not prepare a respring."];
        return;
    }
    [service sendActions:[NSSet setWithObject:action] withResult:^(NSError *error) {
        if (error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                [self showRespringError:error.localizedDescription];
            });
        }
    }];
}

- (void)showRespringError:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Respring"
        message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK"
        style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return P18SettingsSectionCount;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
    case P18SettingsSectionCustomization: return @"✦ Customization";
    case P18SettingsSectionContributors: return @"✧ Contributors";
    case P18SettingsSectionProject: return @"⌘ Project";
    default: return nil;
    }
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == P18SettingsSectionCustomization) {
        return 5;
    }
    if (section == P18SettingsSectionContributors) {
        return sizeof(P18Contributors) / sizeof(P18Contributors[0]);
    }
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == P18SettingsSectionCustomization ? @"Dims in Dark Mode with Automatic icons." : nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == P18SettingsSectionCustomization) {
        UITableViewCell *cell = [[UITableViewCell alloc]
            initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        switch (indexPath.row) {
        case 0:
            cell.textLabel.text = @"Enabled";
            cell.accessoryView = self.enabledSwitch;
            break;
        case 1:
            cell.textLabel.text = @"Tint Widgets";
            cell.accessoryView = self.widgetTintSwitch;
            break;
        case 2:
            cell.textLabel.text = @"Style Tweak Icons";
            cell.accessoryView = self.tweakIconStylingSwitch;
            break;
        case 3:
            cell.textLabel.text = P18IOS18IconArtworkTitle;
            cell.textLabel.numberOfLines = 0;
            cell.accessoryView = self.ios18IconAssetsSwitch;
            break;
        default:
            cell.textLabel.text = @"Auto-Dim Wallpaper";
            cell.accessoryView = self.automaticWallpaperDimmingSwitch;
            break;
        }
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        return cell;
    }

    BOOL profile = indexPath.section == P18SettingsSectionContributors;
    NSString *reuseIdentifier = profile ? P18ProfileCellIdentifier : P18SourceCellIdentifier;
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseIdentifier];
    if (!cell) {
        UITableViewCellStyle style = profile ? UITableViewCellStyleValue1 : UITableViewCellStyleDefault;
        cell = [[UITableViewCell alloc] initWithStyle:style reuseIdentifier:reuseIdentifier];
    }
    if (profile) {
        const P18Contributor *contributor = &P18Contributors[indexPath.row];
        cell.textLabel.text = contributor->name;
        cell.detailTextLabel.text = contributor->role;
        cell.imageView.image = [self linkIconNamed:contributor->avatarName];
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.detailTextLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        cell.detailTextLabel.adjustsFontForContentSizeCategory = YES;
        cell.detailTextLabel.adjustsFontSizeToFitWidth = YES;
        cell.detailTextLabel.minimumScaleFactor = 0.8;
    } else {
        cell.textLabel.text = @"Source Code";
        cell.imageView.image = [self linkIconNamed:@"github"];
    }
    BOOL available = profile || self.repositoryURL != nil;
    cell.imageView.tintColor = available ? cell.tintColor : UIColor.labelColor;
    cell.accessoryView = available ? [self externalLinkIndicator] : nil;
    if (available) {
        cell.accessibilityTraits |= UIAccessibilityTraitLink;
    } else {
        cell.accessibilityTraits &= ~UIAccessibilityTraitLink;
    }
    cell.userInteractionEnabled = available;
    cell.textLabel.textColor = available ? UIColor.labelColor : UIColor.secondaryLabelColor;
    return cell;
}

- (UIImage *)linkIconNamed:(NSString *)name {
    NSBundle *bundle = [NSBundle bundleForClass:self.class];
    UIImage *image = [UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil];
    if (!image) return nil;

    BOOL isGitHub = [name isEqualToString:@"github"];
    CGRect bounds = CGRectMake(0.0, 0.0, 34.0, 34.0);
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size];
    UIImage *sized = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        if (!isGitHub) [[UIBezierPath bezierPathWithOvalInRect:bounds] addClip];
        CGRect artwork = isGitHub ? CGRectInset(bounds, 2.5, 2.5) : bounds;
        [image drawInRect:artwork];
    }];
    if (isGitHub) {
        return [sized imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    return sized;
}

- (UIImageView *)externalLinkIndicator {
    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:13.0
                                                        weight:UIImageSymbolWeightSemibold];
    UIImageView *indicator = [[UIImageView alloc]
        initWithImage:[UIImage systemImageNamed:@"arrow.up.right"
                            withConfiguration:configuration]];
    indicator.tintColor = UIColor.tertiaryLabelColor;
    return indicator;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == P18SettingsSectionCustomization) return;
    NSURL *url = self.repositoryURL;
    if (indexPath.section == P18SettingsSectionContributors) {
        url = [NSURL URLWithString:P18Contributors[indexPath.row].urlString];
    }
    if (!url) return;
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL success) {
        (void)success;
    }];
}

- (void)refreshHeaderArtwork {
    P18IconImageStyle style = P18IconImageStyleLight;
    UIColor *tint = nil;
    if (P18TweakIsEnabled() && P18TweakIconStylingIsEnabled()) {
        P18ReadCurrentIconStyle(&style, &tint);
    }
    BOOL valid = NO;
    uint64_t appearance = P18EncodeAppearance(style, tint, YES, &valid);
    if (!valid || (appearance == self.headerAppearance && self.brandImageView.image)) return;
    UIImage *image = P18PreferencePaneHeaderIcon(style, tint, UIScreen.mainScreen.scale);
    if (!image) return;
    self.headerAppearance = appearance;
    UIImageView *brand = self.brandImageView;
    if (!brand.image || !brand.window || UIAccessibilityIsReduceMotionEnabled()) {
        brand.image = image;
        return;
    }
    [UIView transitionWithView:brand duration:0.22
        options:UIViewAnimationOptionTransitionCrossDissolve | UIViewAnimationOptionBeginFromCurrentState |
                UIViewAnimationOptionAllowUserInteraction
        animations:^{ brand.image = image; } completion:nil];
}

@end
