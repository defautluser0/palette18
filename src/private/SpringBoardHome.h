#import <UIKit/UIKit.h>

@class SBFolderView, SBRootFolderView, SBFolderController, SBRootFolderController;
@class SBFolderIconImageCache;
@class SBHDefaultIconListLayoutProvider, SBIconView, SBIconListView;
@class SBHIconLibraryTableViewController;

typedef struct {
    CGSize size;
    CGFloat scale;
    CGFloat continuousCornerRadius;
} SBIconImageInfo;

@interface SBHIconImageCache : NSObject
@property (nonatomic, readonly) SBIconImageInfo iconImageInfo;
- (void)cacheImagesForIcons:(id)icons;
@end

@interface SBHIconModel : NSObject
@property (nonatomic, readonly) id rootFolder;
@end

@interface SBHLibraryViewController : UIViewController
@property (nonatomic, readonly) id iconViewProvider;
@property (nonatomic, readonly) SBHIconModel *iconModel;
@property (nonatomic, readonly) SBHDefaultIconListLayoutProvider *listLayoutProvider;
@property (nonatomic, readonly) SBHIconImageCache *iconImageCache;
@property (nonatomic, readonly) SBFolderIconImageCache *folderIconImageCache;
@property (nonatomic, readonly) id categoryMapProvider;
@property (nonatomic, readonly) SBHIconLibraryTableViewController *iconTableViewController;
- (void)_setupIconTableViewController:(BOOL)animated;
- (void)_rebuildIconCache;
@end

@interface SBHIconLibraryTableViewController : UIViewController
@property (nonatomic, strong) SBHDefaultIconListLayoutProvider *listLayoutProvider;
@property (nonatomic, strong) SBHIconImageCache *iconImageCache;
- (void)enumerateDisplayedIconViewsUsingBlock:(void (^)(SBIconView *view))block;
@end

@interface _SBHLibraryCollectionOfModelThings : NSObject
@property (nonatomic, readonly, weak) id iconViewProvider;
@property (nonatomic, readonly, weak) SBHIconModel *iconModel;
@property (nonatomic, readonly, weak) id rootFolder;
@property (nonatomic, readonly, weak) SBHDefaultIconListLayoutProvider *listLayoutProvider;
@property (nonatomic, readonly, weak) SBHIconImageCache *iconImageCache;
@property (nonatomic, readonly, weak) SBFolderIconImageCache *folderIconImageCache;
@property (nonatomic, readonly, weak) id categoryMapProvider;
- (instancetype)initWithIconViewProvider:(id)viewProvider
                               iconModel:(SBHIconModel *)model
                              rootFolder:(id)folder
                      listLayoutProvider:(SBHDefaultIconListLayoutProvider *)layoutProvider
                          iconImageCache:(SBHIconImageCache *)imageCache
                    folderIconImageCache:(SBFolderIconImageCache *)folderCache
                     categoryMapProvider:(id)categoryProvider;
- (BOOL)examineModelValidityWithError:(NSError **)error;
@end

@interface SBHIconManager : NSObject
@property (nonatomic, getter=isEditing) BOOL editing;
@property (nonatomic, readonly) SBHIconImageCache *iconImageCache;
@property (nonatomic, readonly) id rootFolder;
@property (nonatomic, strong) SBRootFolderController *rootFolderController;
@property (nonatomic, readonly) SBFolderController *openedFolderController;
@property (nonatomic, strong) SBHDefaultIconListLayoutProvider *listLayoutProvider;
@property (nonatomic) unsigned long long listLayoutProviderLayoutOptions;
@property (nonatomic, readonly) SBFolderIconImageCache *folderIconImageCache;
@property (nonatomic, readonly) UIViewController *rootViewController;
@property (nonatomic, readonly) UIViewController *floatingDockViewController;
- (void)_finishResetRootIconListsReusingPreviousControllers:(BOOL)reuse;
- (void)_prepareToResetRootIconLists;
- (BOOL)relayout;
@end

@interface SBFolderController : UIViewController
@property (nonatomic, readonly) id folderDelegate;
@property (nonatomic, readonly) SBFolderController *outerFolderController;
@property (nonatomic, readonly) SBHDefaultIconListLayoutProvider *listLayoutProvider;
@property (nonatomic, readonly) SBFolderView *folderViewIfLoaded;
@property (nonatomic, strong) SBHIconImageCache *iconImageCache;
@property (nonatomic, strong) SBFolderIconImageCache *folderIconImageCache;
@end

@interface SBRootFolderController : SBFolderController
@property (nonatomic, readonly) SBRootFolderView *rootFolderViewIfLoaded;
@property (nonatomic, readonly) UIView *contentView;
@end

@interface SBFloatyFolderController : SBFolderController
@end

@interface SBHomeScreenButton : UIButton
@end

@interface SBTitledHomeScreenButton : SBHomeScreenButton
@property (nonatomic) NSInteger type;
- (void)setContent:(NSString *)content;
@end

@interface SBFolderView : UIView
@property (nonatomic, readonly) SBHDefaultIconListLayoutProvider *listLayoutProvider;
- (void)enumerateIconListViewsUsingBlock:(void (^)(SBIconListView *list))block;
@end

@interface SBDockView : UIView
- (void)_updateCornerRadii;
@end

@interface SBRootFolderView : SBFolderView
@property (nonatomic, readonly) SBDockView *dockView;
@property (nonatomic, weak) SBRootFolderController *delegate;
@property (nonatomic, strong) SBTitledHomeScreenButton *widgetButton;
@property (nonatomic, strong) SBTitledHomeScreenButton *doneButton;
@property (nonatomic) BOOL showsAddWidgetButton;
- (void)widgetButtonTriggered:(id)sender;
- (void)enterPageManagementUIWithCompletionHandler:(dispatch_block_t)completion;
- (void)setShowsAddWidgetButton:(BOOL)shows animated:(BOOL)animated;
- (void)_updateEditingStateAnimated:(BOOL)animated;
@end

@interface SBHFolderIconVisualConfiguration : NSObject <NSCopying>
@property (nonatomic) CGSize gridCellSize;
@property (nonatomic) CGSize gridCellSpacing;
@end

@interface SBHRootFolderVisualConfiguration : NSObject <NSCopying>
@property (nonatomic) CGFloat dockViewHeight;
@property (nonatomic) CGFloat dockBackgroundViewCornerRadius;
@property (nonatomic) UIEdgeInsets dockBackgroundViewInsets;
@property (nonatomic) UIEdgeInsets dockListViewInsets;
@end

@interface SBIconListGridLayoutConfiguration : NSObject <NSCopying>
@property (nonatomic) unsigned long long numberOfPortraitColumns;
@property (nonatomic) unsigned long long numberOfPortraitRows;
@property (nonatomic) unsigned long long numberOfLandscapeColumns;
@property (nonatomic) unsigned long long numberOfLandscapeRows;
@property (nonatomic) UIEdgeInsets portraitLayoutInsets;
@property (nonatomic, readonly) SBHRootFolderVisualConfiguration *rootFolderVisualConfiguration;
@property (nonatomic) SBIconImageInfo iconImageInfo;
@property (nonatomic, copy) SBHFolderIconVisualConfiguration *folderIconVisualConfiguration;
- (SBIconImageInfo)iconImageInfoForGridSizeClass:(unsigned long long)sizeClass;
- (void)setIconImageInfo:(SBIconImageInfo)info forGridSizeClass:(unsigned long long)sizeClass;
@end

@interface SBIconListGridLayout : NSObject
@property (nonatomic, readonly, copy) SBIconListGridLayoutConfiguration *layoutConfiguration;
- (instancetype)initWithLayoutConfiguration:(SBIconListGridLayoutConfiguration *)configuration;
- (SBIconImageInfo)iconImageInfoForGridSizeClass:(unsigned long long)sizeClass;
@end

@interface SBHDefaultIconListLayoutProvider : NSObject
@property (nonatomic, readonly) unsigned long long screenType;
@property (nonatomic, readonly) unsigned long long layoutOptions;
- (instancetype)initWithScreenType:(unsigned long long)screenType
                     layoutOptions:(unsigned long long)options;
- (SBIconListGridLayout *)layoutForIconLocation:(NSString *)location;
- (unsigned long long)layoutOptionsForIconLocation:(NSString *)location;
- (SBIconListGridLayout *)makeLayoutForIconLocation:(NSString *)location;
@end

@interface SBIconListView : UIView
@property (nonatomic, strong) SBHDefaultIconListLayoutProvider *layoutProvider;
- (void)removeAllIconViews;
- (void)enumerateDisplayedIconViewsUsingBlock:(void (^)(SBIconView *view))block;
- (void)setIconsNeedLayout;
- (void)layoutIconsIfNeeded;
@end

@interface SBIconImageView : UIView
@property (nonatomic, readonly) id icon;
@end

@interface SBFolderIconImageView : SBIconImageView
@property (nonatomic, readonly) UIView *backgroundView;
@end

@interface SBHWidgetContainerView : UIView
@property (nonatomic, readonly) UIView *widgetView;
@end

@interface SBHWidgetStackViewController : UIViewController
@property (nonatomic, weak, readonly) id delegate;
@property (nonatomic, readonly) id visiblyActiveDataSource;
@property (nonatomic, readonly) NSDictionary *widgetContainerViewControllers;
- (BOOL)_createViewControllerForWidgetIfNecessary:(id)dataSource usingSize:(CGSize)size;
- (void)_removeWidget:(id)dataSource animated:(BOOL)animated;
@end

@interface SBHWidgetContainerViewController : UIViewController
@property (nonatomic, readonly) UIViewController *widgetViewController;
@property (nonatomic, readonly) UIView *deactivationSnapshotView;
- (void)multiplexingViewControllerWillDeactivate:(UIViewController *)controller;
@end

@interface SBHMultiplexingViewController : UIViewController
@property (nonatomic, readonly) id identifier;
@property (nonatomic, readonly) id multiplexingManager;
@property (nonatomic, readonly) UIViewController *multiplexedViewController;
@end

@interface SBHMultiplexingManager : NSObject
- (id)activeMultiplexingViewControllerForIdentifier:(id)identifier;
- (void)discardCachedRecentViewControllersForIdentifier:(id)identifier;
@end

@interface SBIconView : UIView
@property (nonatomic, readonly) id icon;
- (void)_updateLabel;
- (void)setLabelAccessoryHidden:(BOOL)hidden;
@property (nonatomic, copy) NSString *location;
@property (nonatomic) BOOL allowsLabelArea;
@property (nonatomic, strong) SBHDefaultIconListLayoutProvider *listLayoutProvider;
@property (nonatomic, strong) SBHIconImageCache *iconImageCache;
@property (nonatomic, strong) SBFolderIconImageCache *folderIconImageCache;
@property (nonatomic, readonly) UIView *labelView;
@property (nonatomic, readonly) UIView *labelAccessoryView;
@property (nonatomic, readonly) UIViewController *customIconImageViewController;
@property (nonatomic) SBIconImageInfo iconImageInfo;
- (CGRect)_frameForImageView;
- (UIView *)_iconImageView;
- (UIView *)currentImageView;
- (void)prepareForReuse;
- (void)setLocation:(NSString *)location animated:(BOOL)animated;
@end
